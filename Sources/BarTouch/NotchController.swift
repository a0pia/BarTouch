import AppKit
import Combine
import SwiftUI

/// Çentiğin üstünde duran, kenarlıksız ve şeffaf panel.
final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar + 1
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
    }

    /// Panel klavyeyi yalnızca bir metin alanına tıklanınca alır; fare üzerinde bekleyip açıldığında
    /// öndeki uygulamada yazılan tuşlar oraya gitmeye devam eder.
    private var wantsKey = false

    override var canBecomeKey: Bool { wantsKey }
    override var canBecomeMain: Bool { false }

    static func isTextInput(_ view: NSView?) -> Bool {
        sequence(first: view, next: { $0?.superview }).contains { $0 is NSText || ($0 as? NSTextField)?.isEditable == true }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, Self.isTextInput(contentView?.hitTest(event.locationInWindow)) {
            wantsKey = true
            makeKey()
        }
        super.sendEvent(event)
    }

    /// Kısayolla açılan panel klavyeyi hemen alır (Esc, ⌘1…⌘9, ok tuşları).
    func takeKeyboard() {
        wantsKey = true
        makeKey()
    }

    /// Klavyeyi öndeki uygulamaya geri verir. Etkinleştirmeyen panelde bunun güvenilir yolu
    /// pencereyi bir an kaldırıp yeniden göstermektir.
    func releaseKeyboard() {
        wantsKey = false
        guard isKeyWindow else { return }
        orderOut(nil)
        orderFrontRegardless()
    }
}

/// Paneldeki ilk tıklamanın da doğrudan SwiftUI'ye ulaşmasını sağlar.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class NotchController {
    private let vm = NotchViewModel()
    private let panel = NotchPanel()
    private var monitors: [Any] = []
    private var closeWork: DispatchWorkItem?
    private var openWork: DispatchWorkItem?
    private var refreshTimer: Timer?
    private var refreshTick = 0
    private var screen: NSScreen?
    private var mediaSub: AnyCancellable?
    private var subscriptions: Set<AnyCancellable> = []
    /// İki parmakla aşağı kaydırmada bu hareket boyunca biriken mesafe.
    private var swipeDistance: CGFloat = 0
    private var swipeFired = false
    private enum SwipeAxis { case horizontal, vertical }
    private var swipeAxis: SwipeAxis?
    /// Kısayolla açıldıysa fare panele girene kadar kendiliğinden kapanmaz.
    private var openedByKeyboard = false
    /// Görünmez yoklama penceresi: tam ekran alanlarına katılmaz, dolayısıyla etkin alanda
    /// olmaması önde tam ekran bir uygulama olduğunu gösterir (izin gerektirmez).
    private let spaceProbe: NSWindow = {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
                         styleMask: .borderless, backing: .buffered, defer: false)
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        w.alphaValue = 0
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        return w
    }()

    /// "Gizle" kipinde görünmeyen çentik hiçbir harekete tepki vermez.
    private var isIdleZoneDisabled: Bool {
        !vm.hasPhysicalNotch && AppSettings.shared.notchlessMode == .hidden
    }

    /// Açık paneldeki gölge vb. için şeffaf pay.
    private let padding = CGSize(width: 40, height: 30)

    /// Bu denetleyicinin sabit ekranı; nil ise çentikli (yoksa ana) ekran ya da fareyi izleyen ekran.
    let displayID: CGDirectDisplayID?
    private var screenObserver: NSObjectProtocol?

    var screenFrame: NSRect { screen?.frame ?? .zero }

    init(displayID: CGDirectDisplayID? = nil) {
        self.displayID = displayID
        let root = NotchView(vm: vm,
                             onOpen: { [weak self] in self?.open() },
                             onFileDragEnter: { [weak self] in self?.openForDrop() })
        panel.contentView = NotchHostingView(rootView: root)
        reposition()
        spaceProbe.orderFrontRegardless()
        installMonitors()
        vm.requestClose = { [weak self] in self?.close() }
        startNowPlaying()
        startLiveFeatures()

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }
    }

    /// Bu denetleyiciyi kaldırır: panel gizlenir, izleyiciler bırakılır.
    func teardown() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        refreshTimer?.invalidate()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        subscriptions = []
        mediaSub = nil
        panel.orderOut(nil)
        spaceProbe.orderOut(nil)
    }

    /// Koordinatörden gelen bildirimler (pano, zamanlayıcı, takvim, ses göstergesi).
    func show(_ peek: Peek) { vm.show(peek) }

    // MARK: - Konumlandırma

    private func screenForPanel() -> NSScreen? {
        if let displayID {
            return NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID }
        }
        return NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// "Fare" kipinde: kapalıyken fare başka bir ekranın üst kısmına gelince panel oraya taşınır.
    private func followMouseIfNeeded(_ mouse: NSPoint) {
        guard displayID == nil, vm.state == .closed, AppSettings.shared.screenMode == .followMouse,
              let target = NSScreen.screens.first(where: { $0.frame.contains(mouse) }),
              target !== screen, mouse.y > target.frame.maxY - 100 else { return }
        reposition(on: target)
    }

    /// Ekran ayarı ya da bağlı ekranlar değişince koordinatör çağırır.
    func refreshScreen() { reposition() }

    private func reposition(on forced: NSScreen? = nil) {
        // Kapak kapanıp harici ekran çıkarken bir an hiç ekran olmayabilir.
        guard let s = forced ?? (AppSettings.shared.screenMode == .followMouse && displayID == nil ? screen.flatMap { NSScreen.screens.contains($0) ? $0 : nil } : nil) ?? screenForPanel() else {
            screen = nil
            panel.orderOut(nil)
            return
        }
        screen = s
        vm.notchSize = Self.notchSize(of: s)
        vm.hasPhysicalNotch = s.safeAreaInsets.top > 0

        let size = CGSize(width: vm.maxOpenSize.width + padding.width,
                          height: vm.maxOpenSize.height + padding.height)
        let origin = CGPoint(x: s.frame.midX - size.width / 2, y: s.frame.maxY - size.height)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    private static func notchSize(of s: NSScreen) -> CGSize {
        let top = s.safeAreaInsets.top
        if top > 0, let left = s.auxiliaryTopLeftArea, let right = s.auxiliaryTopRightArea {
            return CGSize(width: s.frame.width - left.width - right.width, height: top)
        }
        let menuBar = s.frame.maxY - s.visibleFrame.maxY
        return CGSize(width: 180, height: max(menuBar, 24))
    }

    /// Farenin "içeride" sayıldığı alan (ekran koordinatlarında).
    private func activeRect() -> NSRect {
        guard let s = screen else { return .zero }
        let size: CGSize
        if vm.state == .open {
            // Kenarlarda küçük bir pay: fare hafifçe taşınca geri sayım başlamasın.
            size = CGSize(width: vm.openSize.width + 24, height: vm.openSize.height + 16)
        } else {
            let current = vm.currentSize
            size = CGSize(width: max(current.width, vm.hoverSize.width), height: max(current.height, vm.hoverSize.height))
        }
        // Ekranın en üst pikseli de dahil olsun diye 1 pt yukarı taşır.
        var rect = NSRect(x: s.frame.midX - size.width / 2,
                          y: s.frame.maxY - size.height,
                          width: size.width,
                          height: size.height + 1)
        if vm.showsTimerBar {
            let bar = vm.timerBarSize
            rect = rect.union(NSRect(x: s.frame.midX + vm.notchSize.width / 2 - bar.width,
                                     y: s.frame.maxY - bar.height,
                                     width: bar.width,
                                     height: bar.height + 1))
        }
        if vm.showsMiniCounter {
            // Çentiğin altındaki küçük sayaç (tıklanabilsin diye).
            let height = vm.notchSize.height + vm.miniCounterHeight
            rect = rect.union(NSRect(x: s.frame.midX - vm.miniCounterWidth / 2, y: s.frame.maxY - height,
                                     width: vm.miniCounterWidth, height: height + 1))
        }
        if vm.showsLiveActivity {
            let bar = vm.liveBarSize
            rect = rect.union(NSRect(x: s.frame.midX - vm.notchSize.width / 2,
                                     y: s.frame.maxY - bar.height,
                                     width: bar.width,
                                     height: bar.height + 1))
        }
        return rect
    }

    // MARK: - Kapalıyken çalan şarkı

    /// Şarkı değişimleri ve Spotify'ın açılıp kapanması bildirimlerle gelir; yoklama yoktur.
    private func startNowPlaying() {
        let media = MediaCenter.shared
        mediaSub = media.$track
            .removeDuplicates { $0?.name == $1?.name && $0?.isPlaying == $1?.isPlaying && $0?.artworkURL == $1?.artworkURL }
            .sink { [weak self] track in self?.vm.nowPlaying = track }
        media.refresh()
    }

    // MARK: - Seviye göstergesi, zamanlayıcı, takvim, ayarlar

    private func startLiveFeatures() {
        let timer = TimerController.shared
        let timerRunning = timer.$endsAt.combineLatest(timer.$pausedRemaining).map { $0 != nil || $1 != nil }
        // Geri sayım, Pomodoro ve kronometre çentiğin altındaki küçük sayaçta görünür
        // (kameranın solundaki şerit artık kullanılmıyor).
        let stopwatch = Stopwatch.shared
        timerRunning.combineLatest(stopwatch.$startedAt, stopwatch.$accumulated)
            .map { running, started, accumulated in running || started != nil || accumulated > 0 }
            .removeDuplicates()
            .sink { [weak self] active in self?.vm.miniCounterActive = active }
            .store(in: &subscriptions)

        // Sekme gizlenince seçili sekme görünür bir sekmeye geçsin.
        AppSettings.shared.$hiddenTabs
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.vm.ensureVisibleTab() }
            .store(in: &subscriptions)
    }

    /// Çentiğe dosya sürüklenince rafı açar.
    private func openForDrop() {
        guard !AppSettings.shared.hiddenTabs.contains(NotchViewModel.Tab.shelf.rawValue) else { return }
        vm.showsSettings = false
        if vm.state != .open {
            vm.clearPeek()
            vm.tab = .shelf
            open()
        } else if vm.tab != .shelf {
            withAnimation(.liquid) { vm.tab = .shelf }
        }
    }

    // MARK: - Klavye

    func handleHotKey(_ action: GlobalHotKeys.Action) {
        switch action {
        case .toggle:
            if vm.state == .open { close() } else { openFromShortcut(tab: nil) }
        case .clipboard:
            if vm.state == .open, vm.tab == .clipboard { close() } else { openFromShortcut(tab: .clipboard) }
        }
    }

    private func openFromShortcut(tab: NotchViewModel.Tab?) {
        guard screen != nil else { return }
        vm.showsSettings = false
        vm.clearPeek()
        if let tab, vm.visibleTabs.contains(tab) { vm.tab = tab }
        open()
        openedByKeyboard = true
        panel.ignoresMouseEvents = false
        panel.takeKeyboard()
    }

    /// Panel klavyedeyken: Esc kapatır, ⌘1…⌘9 ve ←/→ sekme değiştirir (metin yazarken ok tuşlarına dokunmaz).
    private func handleKey(_ event: NSEvent) -> Bool {
        guard vm.state == .open, event.window === panel else { return false }
        if event.keyCode == 53 { close(); return true }
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let number = Int(event.charactersIgnoringModifiers ?? "") {
            vm.selectTab(number: number)
            return true
        }
        guard !(panel.firstResponder is NSText), event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty else { return false }
        switch event.keyCode {
        case 123: vm.cycleTab(by: -1); return true
        case 124: vm.cycleTab(by: 1); return true
        default: return false
        }
    }

    // MARK: - Fare takibi

    private func installMonitors() {
        let moveMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        let clickMask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]

        if let m = NSEvent.addGlobalMonitorForEvents(matching: moveMask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.handleMouseMove() }
        }) { monitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: moveMask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleMouseMove() }
            return event
        }) { monitors.append(m) }

        // Başka bir uygulamaya tıklanınca paneli kapat.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: clickMask, handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.vm.state == .open,
                      !self.activeRect().contains(NSEvent.mouseLocation) else { return }
                self.close()
            }
        }) { monitors.append(m) }

        // Kısayollar: çentiğe çift tıklama ya da üzerindeyken iki parmakla aşağı kaydırma ekran görüntüsü aracını açar.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] event in
            guard event.clickCount == 2 else { return event }
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, AppSettings.shared.swipeOpensScreenshot, !self.isIdleZoneDisabled,
                      self.cameraRect().contains(NSEvent.mouseLocation) else { return false }
                self.openScreenshotTool()
                return true
            }
            return handled ? nil : event
        }) { monitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleKey(event) ?? false } ? nil : event
        }) { monitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleScroll(event) ?? false } ? nil : event
        }) { monitors.append(m) }

        if let m = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            MainActor.assumeIsolated { _ = self?.handleScroll(event) }
        }) { monitors.append(m) }
    }

    /// Fiziksel çentiğin (kameranın) ekrandaki alanı; açık paneldeki sekme düğmeleri bunun dışında kalır.
    private func cameraRect() -> NSRect {
        guard let s = screen else { return .zero }
        let size = vm.notchSize
        return NSRect(x: s.frame.midX - size.width / 2, y: s.frame.maxY - size.height,
                      width: size.width, height: size.height + 1)
    }

    /// Kapalı çentiğin üzerindeki kaydırmalar; olayı tükettiyse true döner.
    /// - İki parmakla aşağı: ekran görüntüsü aracı.
    /// - İki parmakla yana (sağ = artır) ya da fare tekerleği: ses.
    private func handleScroll(_ event: NSEvent) -> Bool {
        // Açık paneldeki listeler normal kaydırılsın.
        guard vm.state != .open, !isIdleZoneDisabled, activeRect().contains(NSEvent.mouseLocation) else { return false }
        let scrollVolume = AppSettings.shared.scrollAdjustsVolume

        // Fare tekerleği: her tık sistem tuşları gibi 1/16 adım.
        if !event.hasPreciseScrollingDeltas {
            guard scrollVolume, event.scrollingDeltaY != 0 else { return false }
            let up = (event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY) > 0
            LevelMonitor.shared.nudgeVolume(by: up ? 1 / 16 : -1 / 16)
            return true
        }
        // Ataletli devam sayılmaz.
        guard event.momentumPhase.isEmpty else { return true }
        if event.phase.contains(.began) {
            swipeDistance = 0
            swipeFired = false
            swipeAxis = nil
        }
        // Doğal kaydırma açıksa işaret ters gelir; parmakların gerçek yönüne çevir (aşağı/sağ = pozitif).
        let dy = event.isDirectionInvertedFromDevice ? event.scrollingDeltaY : -event.scrollingDeltaY
        let dx = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        // İlk belirgin harekete göre eksen kilitlenir; çapraz hareket iki işi birden yapmasın.
        if swipeAxis == nil, abs(dx) + abs(dy) > 6 {
            swipeAxis = abs(dx) > abs(dy) ? .horizontal : .vertical
        }
        switch swipeAxis {
        case .horizontal?:
            if scrollVolume { LevelMonitor.shared.nudgeVolume(by: Float(dx) * 0.004) }
        case .vertical?:
            guard AppSettings.shared.swipeOpensScreenshot else { break }
            swipeDistance += dy
            if !swipeFired, swipeDistance > 60 {
                swipeFired = true
                openScreenshotTool()
            }
        case nil:
            break
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            swipeDistance = 0
            swipeAxis = nil
        }
        return true
    }

    private func openScreenshotTool() {
        close()
        vm.clearPeek()
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        // ⇧⌘5 ile açılan araç çubuğunun aynısı.
        let app = URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app")
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    private func handleMouseMove() {
        let mouse = NSEvent.mouseLocation
        followMouseIfNeeded(mouse)
        // Ucuz ön kontrol: kapalıyken fare ekranın üst kısmından uzaktaysa hesap yapma.
        if vm.state == .closed, let s = screen, mouse.y < s.frame.maxY - 140 {
            if !panel.ignoresMouseEvents { panel.ignoresMouseEvents = true }
            return
        }
        let inside = activeRect().contains(mouse)
        // Pencere özelliğini yalnızca değişince yaz (her fare hareketinde pencere sunucusuna gitmesin).
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        if inside, vm.state != .open, let s = screen {
            // Fare konumu yalnızca damla görünürken kullanılır; küçük oynamalarda yayınlanmaz ki
            // her fare olayında tüm çentik görünümü yeniden hesaplanmasın.
            if vm.state == .hovering, vm.opensOnHover, !vm.hasPeek {
                let x = max(-1, min(1, (mouse.x - s.frame.midX) / (vm.currentSize.width / 2)))
                if abs(x - vm.hoverX) > 0.02 { vm.hoverX = x }
            }
            // Seviye göstergesiyle uğraşırken kapanmasın.
            if vm.hasLevelPeek { vm.extendPeek() }
        }

        switch vm.state {
        case .closed where inside:
            if isIdleZoneDisabled || (AppSettings.shared.disabledInFullScreen && !spaceProbe.isOnActiveSpace) { break }
            vm.state = .hovering
            // "Tıklayınca aç" kipinde çentik yalnızca hafifçe büyür; bekleyince açılmaz.
            if vm.opensOnHover {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                scheduleOpen()
            }
        case .hovering where !inside:
            cancelOpen()
            vm.state = .closed
        case .open:
            // Ayarlar açıkken fare çıkınca kapanmaz (açılır menüler panelin dışına taşabilir);
            // dışarı tıklayınca ya da dişliye yeniden basınca kapanır.
            if inside { openedByKeyboard = false }
            if inside || vm.showsSettings || openedByKeyboard { cancelClose() } else { scheduleClose() }
        default:
            break
        }
    }

    // MARK: - Aç / kapat

    private func open() {
        cancelOpen()
        cancelClose()
        if vm.state != .open {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        if let tab = vm.peek?.tab, vm.visibleTabs.contains(tab) { vm.tab = tab }
        vm.ensureVisibleTab()
        vm.clearPeek()
        vm.state = .open
        panel.ignoresMouseEvents = false

        vm.refreshVisible()
        refreshTimer?.invalidate()
        refreshTick = 0
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refreshTick += 1
                self.vm.refreshVisible(tick: self.refreshTick)
            }
        }
        refreshTimer?.tolerance = 0.2
    }

    private func close() {
        cancelOpen()
        cancelClose()
        vm.state = .closed
        vm.showsSettings = false
        panel.ignoresMouseEvents = true
        panel.releaseKeyboard()
        openedByKeyboard = false
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    private func scheduleClose() {
        guard closeWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.close() }
        closeWork = work
        vm.isClosingSoon = true
        DispatchQueue.main.asyncAfter(deadline: .now() + vm.closeDelay, execute: work)
    }

    private func cancelClose() {
        closeWork?.cancel()
        closeWork = nil
        if vm.isClosingSoon { vm.isClosingSoon = false }
    }

    /// Fare çentikte `dwellDuration` boyunca kalırsa paneli açar.
    private func scheduleOpen() {
        cancelOpen()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.vm.state == .hovering else { return }
            // Seviye göstergesi açıkken (ör. çubuğu sürüklerken) panel açılmasın; gösterge bitince yeniden dene.
            if self.vm.hasLevelPeek { self.scheduleOpen(); return }
            self.open()
        }
        openWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + vm.dwellDuration, execute: work)
    }

    private func cancelOpen() {
        openWork?.cancel()
        openWork = nil
    }
}
