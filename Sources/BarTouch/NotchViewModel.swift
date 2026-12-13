import SwiftUI

/// Kapalı çentiğin altından kısa süre düşen bildirim.
enum Peek: Equatable {
    /// Kopyalanan öğe.
    case clip(ClipItem)
    /// Ses / parlaklık / klavye ışığı seviyesi.
    case level(LevelReading)
    /// Yaklaşan takvim etkinliği.
    case calendar(CalendarAlert)
    /// Biten zamanlayıcı ya da Pomodoro aşaması.
    case timer(TimerNotice)

    /// Aynı türün art arda gelen güncellemeleri aynı kimliği taşır; böylece seviye göstergesi
    /// her tuşta yeniden açılmaz, yerinde akar.
    var id: String {
        switch self {
        case .clip(let item): return "clip-\(item.id)"
        case .level(let reading): return "level-\(reading.kind.rawValue)"
        case .calendar(let alert): return "calendar-\(alert.id)"
        case .timer(let notice): return "timer-\(notice.id)"
        }
    }

    /// Kameranın iki yanına eklenen toplam genişlik.
    var extraWidth: CGFloat {
        switch self {
        case .clip: return 180
        case .level: return 170
        case .calendar: return 250
        case .timer: return 210
        }
    }

    var duration: TimeInterval {
        switch self {
        case .clip: return 1.8
        case .level: return 1.6
        case .calendar: return 7
        case .timer: return 5
        }
    }

    /// Bildirime tıklayınca açılacak sekme.
    var tab: NotchViewModel.Tab? {
        switch self {
        case .clip: return .clipboard
        case .level: return .controls
        case .calendar: return .home
        case .timer: return .timer
        }
    }
}

@MainActor
final class NotchViewModel: ObservableObject {
    enum State { case closed, hovering, open }

    enum Tab: String, CaseIterable {
        case home, launcher, media, clipboard, shelf, timer, tools, mirror, controls, mixer, wallpaper, bluetooth

        var symbol: String {
            switch self {
            case .home: return "house.fill"
            case .launcher: return "square.grid.3x3.fill"
            case .media: return "play.rectangle.fill"
            case .clipboard: return "doc.on.clipboard.fill"
            case .shelf: return "tray.full.fill"
            case .timer: return "timer"
            case .tools: return "wand.and.stars"
            case .mirror: return "person.crop.square.fill"
            case .controls: return "slider.horizontal.3"
            case .mixer: return "slider.vertical.3"
            case .wallpaper: return "photo.artframe"
            case .bluetooth: return "dot.radiowaves.left.and.right"
            }
        }

        var title: String {
            switch self {
            case .home: return L("Ana sayfa", "Home")
            case .launcher: return L("Uygulamalar", "Apps")
            case .media: return L("Medya", "Media")
            case .clipboard: return L("Pano", "Clipboard")
            case .shelf: return L("Dosya rafı", "File shelf")
            case .timer: return L("Zamanlayıcı", "Timer")
            case .tools: return L("Araçlar", "Tools")
            case .mirror: return L("Ayna", "Mirror")
            case .controls: return L("Ses ve klavye", "Sound & keyboard")
            case .mixer: return L("Ses karıştırıcı", "Volume mixer")
            case .wallpaper: return L("Canlı duvar kağıdı", "Live wallpaper")
            case .bluetooth: return "Bluetooth"
            }
        }
    }

    private let settings = AppSettings.shared

    @Published var state: State = .closed {
        didSet {
            if state == .open, oldValue != .open { PanelAppearance.openedAt = Date() }
        }
    }
    @Published var tab: Tab = .media {
        didSet {
            let all = Tab.allCases
            tabEdge = (all.firstIndex(of: tab) ?? 0) >= (all.firstIndex(of: oldValue) ?? 0) ? .trailing : .leading
            refreshVisible()
        }
    }
    /// Sekme geçiş animasyonunun yönü.
    private(set) var tabEdge: Edge = .trailing
    /// Fare açık panelden çıktı, kapanma geri sayımı sürüyor.
    @Published var isClosingSoon = false
    /// Beklerken farenin çentiğe göre yatay konumu (-1 sol kenar, 1 sağ kenar).
    @Published var hoverX: CGFloat = 0
    /// Fiziksel çentiğin boyutu (çentik yoksa menü çubuğu yüksekliğinde sahte bir çentik).
    @Published var notchSize = CGSize(width: 200, height: 32)
    /// Kapalı çentikte kısa süre gösterilen bildirim.
    @Published private(set) var peek: Peek?
    /// Spotify'da çalan şarkı; kapalı çentiğin sağında küçük gösterilir.
    @Published var nowPlaying: MediaTrack?
    /// Zamanlayıcı çalışıyor mu (kapalı çentiğin solunda geri sayım şeridi).
    @Published var timerActive = false
    /// Panelin üzerine dosya sürükleniyor.
    @Published var isDropTargeted = false
    /// Ekranda fiziksel bir çentik var mı?
    @Published var hasPhysicalNotch = true
    private var peekWork: DispatchWorkItem?
    /// Görünümlerin paneli kapatmasını isteyebilmesi için (ör. uygulama açıldıktan sonra).
    var requestClose: (() -> Void)?

    /// Ayarlar panelin içinde açıkken panel aşağı doğru uzar.
    @Published var showsSettings = false
    private let baseOpenSize = CGSize(width: 700, height: 240)
    private let settingsOpenSize = CGSize(width: 700, height: 600)
    var openSize: CGSize { showsSettings ? settingsOpenSize : baseOpenSize }
    /// Panelin penceresi en büyük hâle göre boyutlanır.
    var maxOpenSize: CGSize { settingsOpenSize }
    let hoverGrowth = CGSize(width: 36, height: 8)

    var openOpacity: Double { settings.panelOpacity }
    var dwellDuration: TimeInterval { settings.dwellDuration }
    var closeDelay: TimeInterval { settings.closeDelay }
    var opensOnHover: Bool { settings.openMode == .hover }

    /// Çentiksiz ekranda boştaki siyah şekil menü başlıklarını kapatmasın diye gizlenebilir.
    static func hidesIdleShape(mode: AppSettings.NotchlessMode, hasNotch: Bool, state: State, hasPeek: Bool) -> Bool {
        guard !hasNotch, state != .open, !hasPeek else { return false }
        switch mode {
        case .always: return false
        case .onHover: return state == .closed
        case .hidden: return true
        }
    }

    func cycleTab(by offset: Int) {
        let tabs = visibleTabs
        let i = tabs.firstIndex(of: tab) ?? 0
        withAnimation(.liquid) { tab = tabs[(i + offset + tabs.count) % tabs.count] }
    }

    /// ⌘1…⌘9: görünen sekmeler arasından sırayla seçer.
    func selectTab(number: Int) {
        let tabs = visibleTabs
        guard number >= 1, number <= tabs.count else { return }
        withAnimation(.liquid) { tab = tabs[number - 1] }
    }

    /// Üst şeride sığmayan sekmeler "⋯" menüsüne gider; seçili sekme her zaman şeritte kalır.
    static func splitTabs(_ tabs: [Tab], selected: Tab, limit: Int) -> (bar: [Tab], overflow: [Tab]) {
        guard tabs.count > limit else { return (tabs, []) }
        var bar = Array(tabs.prefix(limit - 1))
        if !bar.contains(selected), tabs.contains(selected) { bar[bar.count - 1] = selected }
        return (bar, tabs.filter { !bar.contains($0) })
    }

    /// Ayarlarda gizlenmemiş sekmeler (en az biri her zaman görünür).
    var visibleTabs: [Tab] {
        let tabs = Tab.allCases.filter { !settings.hiddenTabs.contains($0.rawValue) }
        return tabs.isEmpty ? [.home] : tabs
    }

    /// Seçili sekme gizlendiyse ilk görünen sekmeye geçer.
    func ensureVisibleTab() {
        if !visibleTabs.contains(tab) { tab = visibleTabs[0] }
    }

    var hoverSize: CGSize {
        CGSize(width: notchSize.width + hoverGrowth.width, height: notchSize.height + hoverGrowth.height)
    }

    var peekSize: CGSize {
        CGSize(width: notchSize.width + (peek?.extraWidth ?? 180), height: notchSize.height + 26)
    }

    var hasPeek: Bool { peek != nil }
    var peekID: String { peek?.id ?? "" }

    /// Kapalı çentikteki şarkı şeridinin açık/kapalı ayarı (medya sekmesinden değiştirilir).
    static let liveActivityKey = "showsNowPlayingBar"
    static var liveActivityEnabled: Bool { UserDefaults.standard.object(forKey: liveActivityKey) as? Bool ?? true }

    /// Kapalıyken çalan şarkı gösteriliyor mu?
    var showsLiveActivity: Bool {
        Self.liveActivityEnabled && state != .open && !hasPeek && nowPlaying?.isPlaying == true
    }

    /// Kameranın sağındaki şerit genişliği (kapak, ekolayzer ve şarkı adı); ad sığmazsa kayar.
    let liveRightWidth: CGFloat = 200
    /// Şerit kameranın sol kenarından başlayıp sağa uzanır; çentik büyürken o yerinde kalır.
    var liveBarSize: CGSize {
        CGSize(width: notchSize.width + liveRightWidth, height: notchSize.height)
    }

    /// Kameranın solundaki zamanlayıcı şeridi.
    let timerLeftWidth: CGFloat = 120
    var timerBarSize: CGSize {
        CGSize(width: notchSize.width + timerLeftWidth, height: notchSize.height)
    }
    var showsTimerBar: Bool { state != .open && !hasPeek && timerActive }

    /// Zamanlayıcı, Pomodoro ya da kronometre çalışırken çentiğin hemen altındaki küçük sayaç.
    @Published var miniCounterActive = false
    let miniCounterHeight: CGFloat = 16
    /// Küçük sayacın tıklama alanı genişliği (sayaç yazısı kadar dar, çentikten küçük).
    let miniCounterWidth: CGFloat = 84
    var showsMiniCounter: Bool { miniCounterActive && state != .open && !hasPeek }

    /// Ana çentiğin (kamera kısmının) boyutu; şeritler bundan bağımsızdır.
    var currentSize: CGSize {
        if state != .open, hasPeek { return peekSize }
        switch state {
        case .closed: return notchSize
        case .hovering: return hoverSize
        case .open: return openSize
        }
    }

    func show(_ newPeek: Peek) {
        guard state != .open else { return }
        if case .level = newPeek, !settings.showsLevelHUD { return }
        peek = newPeek
        schedulePeekEnd(after: newPeek.duration)
    }

    private func schedulePeekEnd(after delay: TimeInterval) {
        peekWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.peek = nil }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Seviye göstergesi açık mı (üzerindeyken panel kendiliğinden açılmaz, gösterge kapanmaz).
    var hasLevelPeek: Bool {
        if case .level = peek { return true }
        return false
    }

    /// Fare göstergenin üzerindeyken kapanmayı erteler.
    func extendPeek() {
        guard let peek else { return }
        schedulePeekEnd(after: max(1.2, peek.duration * 0.75))
    }

    func clearPeek() {
        peekWork?.cancel()
        peek = nil
    }

    /// Yalnızca görünen sekmenin verilerini yeniler. `tick` panel açıkken saniyede bir artar;
    /// pahalı yenilemeler (aygıt listeleri) her saniye değil daha seyrek yapılır.
    func refreshVisible(tick: Int = 0) {
        switch tab {
        case .home:
            CalendarService.shared.refreshIfNeeded()
        case .clipboard, .wallpaper, .shelf, .timer, .mirror:
            break
        case .tools:
            SystemStats.shared.sample()
        case .launcher:
            if tick % 2 == 0 { AppLauncher.shared.refreshRunning() }
        case .media:
            // Arada bir eşitlenir (Spotify'dan sarma bildirim yayınlamaz); diğer saniyelerde yerelde ilerler.
            if tick % 10 == 0 { MediaCenter.shared.refresh() } else { MediaCenter.shared.active.advance() }
        case .controls:
            if tick % 2 == 0 {
                AudioController.shared.refresh()
                KeyboardBacklight.shared.refresh()
            }
        case .bluetooth:
            if tick % 3 == 0 { BluetoothController.shared.refresh() }
        case .mixer:
            if tick % 2 == 0 {
                AudioMixer.shared.refresh()
                AudioController.shared.refresh()
            }
        }
    }
}
