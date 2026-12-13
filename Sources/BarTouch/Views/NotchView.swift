import SwiftUI
import UniformTypeIdentifiers

struct NotchView: View {
    @ObservedObject var vm: NotchViewModel
    static let openTopRadius: CGFloat = 10
    static let openBottomRadius: CGFloat = 14

    /// Çentiğe tıklanınca (ya da bildirime) paneli açar.
    let onOpen: () -> Void
    /// Panelin üzerine dosya sürüklenince rafı açar.
    let onFileDragEnter: () -> Void
    @ObservedObject private var settings = AppSettings.shared
    // Ayar değişince görünüm yeniden çizilsin diye; değer vm.showsLiveActivity içinde okunur.
    @AppStorage(NotchViewModel.liveActivityKey) private var liveActivityEnabled = true

    private var isOpen: Bool { vm.state == .open }
    private var isHovering: Bool { vm.state == .hovering }

    /// Raf sekmesi gizliyken dosya bırakma kabul edilmez; görünmeyen bir rafa eklenmesin.
    private var shelfEnabled: Bool { !settings.hiddenTabs.contains(NotchViewModel.Tab.shelf.rawValue) }

    var body: some View {
        let size = vm.currentSize

        let shape = NotchShape(topRadius: isOpen ? Self.openTopRadius : 6,
                               bottomRadius: isOpen ? Self.openBottomRadius : vm.hasPeek ? 14 : isHovering ? 12 : 10)

        ZStack(alignment: .top) {
            // İki parça: kameranın hizasında tam siyah üst şerit (fiziksel çentikle kaynaşır) ve altında
            // koyu gri gövde. Kapalıyken gövde de siyahtır; açılırken griye geçer. Arkası bulanık, hafif şeffaf.
            ZStack(alignment: .top) {
                Color(white: isOpen ? 0.025 : 0).opacity(isOpen ? vm.openOpacity : 1)
                Color.black
                    .frame(height: vm.notchSize.height)
                    .overlay(alignment: .bottom) {
                        // İki parçayı ayıran ince, keskin çizgi.
                        Rectangle().fill(.white.opacity(isOpen ? 0.07 : 0)).frame(height: 1)
                    }
            }
            .clipShape(shape)
                .background {
                    if isOpen {
                        // Bulanık arka plan ve dış gölge AppKit'te çizilir (bkz. PanelBackdrop):
                        // SwiftUI maskesiyle kırpılan bulanıklık, panel yeniden çizildikçe gidip geliyordu.
                        PanelBackdrop(topRadius: Self.openTopRadius, bottomRadius: Self.openBottomRadius,
                                      inset: PanelBackdrop.shadowRoom)
                            .padding(-PanelBackdrop.shadowRoom)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .bottom) {
                    // Beklerken çentiğin altından sarkan sıvı damla.
                    if isHovering && vm.opensOnHover {
                        // GPU'da (Metal) çizilen sıvı; kenar ışığı tema renginde.
                        GPULiquidDrop(duration: vm.dwellDuration, hoverX: vm.hoverX)
                            .frame(width: 72, height: 64)
                            // Damlanın üstü çentiğin 8 pt içinden başlar, böylece kenarla kaynaşır.
                            .alignmentGuide(.bottom) { _ in 8 }
                            // Fareyi yatayda takip eder.
                            .offset(x: vm.hoverX * max(0, vm.currentSize.width / 2 - 36))
                            .animation(.liquidSnappy, value: vm.hoverX)
                            .transition(.opacity.combined(with: .scale(scale: 0.4, anchor: .top)))
                    }
                }

            if isOpen {
                ExpandedContent(vm: vm)
                    .padding(.horizontal, 30)
                    // İçerik her zaman panelin son boyutunda yerleşir: çentik büyürken ya da sekme değişirken
                    // öğeler yeniden boyutlanıp kaymaz. Maske/şekil kırpması kullanılmaz: AppKit tabanlı
                    // görünümler (not kutusu, kaydırılan listeler) maske altında titreyip bir an kayboluyordu.
                    .frame(width: vm.openSize.width, height: vm.openSize.height, alignment: .top)
                    // Fare panelden çıkınca kapanacağını hafif soluklaşarak gösterir (küçülme yok, titremesin).
                    .opacity(vm.isClosingSoon ? 0.7 : 1)
                    .animation(.easeInOut(duration: 0.35), value: vm.isClosingSoon)
                    // Dynamic Island gibi: içerik çentik büyürken bulanıklıktan netleşip üstten kayarak gelir,
                    // kapanırken bulanıklaşarak kaybolur.
                    .transition(.islandContent)
            } else if let peek = vm.peek {
                Group {
                    switch peek {
                    case .clip(let item): ClipboardPeek(item: item)
                    case .level(let reading): LevelPeek(reading: reading)
                    case .calendar(let alert): CalendarPeek(alert: alert)
                    case .timer(let notice): TimerPeek(notice: notice)
                    }
                }
                .id(vm.peekID)
                .transition(.islandContent)
            }

            if isHovering && vm.opensOnHover {
                // Yalnızca fiziksel çentiğin (kameranın) altında, ortalı dolar.
                DwellIndicator(duration: vm.dwellDuration)
                    .frame(width: max(0, vm.notchSize.width - 24))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 3)
                    .transition(.opacity)
            }
        }
        // Dynamic Island morfu: çentik genişlik ve yükseklikte aynı anda, tek bir yayla büyür.
        // Açılış hafif yaylı (biraz taşar), kapanış taşmasız.
        .frame(width: size.width, height: size.height)
        .opacity(NotchViewModel.hidesIdleShape(mode: settings.notchlessMode, hasNotch: vm.hasPhysicalNotch,
                                               state: vm.state, hasPeek: vm.hasPeek || vm.miniCounterActive) ? 0 : 1)
        .overlay(alignment: .bottom) {
            // Pomodoro / kronometre: çentiğin altından sarkan, yalnızca yazısı kadar geniş küçük sayaç.
            // Tıklayınca zamanlayıcı sekmesi açılır.
            if vm.showsMiniCounter && !(isHovering && vm.opensOnHover) {
                MiniCounter()
                    .padding(.horizontal, 8)
                    .frame(height: vm.miniCounterHeight)
                    .background(UnevenRoundedRectangle(bottomLeadingRadius: 7, bottomTrailingRadius: 7, style: .continuous)
                        .fill(.black))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        vm.tab = .timer
                        onOpen()
                    }
                    // Çentiğin alt kenarından aşağı sarkar (kameranın arkasında kalıp görünmez olmasın).
                    // Üstteki 1 pt çentikle örtüşür, arada çizgi kalmaz.
                    .offset(y: vm.miniCounterHeight - 1)
                    .transition(.opacity.combined(with: .scale(scale: 0.6, anchor: .top)))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if !isOpen { onOpen() } }
        .overlay(alignment: .top) {
            // Şarkı şeridi menü çubuğunda sabit durur: çentik büyüyüp esnerken o kıpırdamaz.
            if let track = vm.nowPlaying, vm.showsLiveActivity {
                // Müzik kısmına tıklayınca doğrudan müzik sekmesi açılır; ortası normal çentik gibi davranır.
                NowPlayingBar(track: track, notchSize: vm.notchSize, rightWidth: vm.liveRightWidth) {
                    vm.tab = .media
                    onOpen()
                }
                .offset(x: vm.liveRightWidth / 2)
                    .transition(.barReveal(from: vm.notchSize.width / vm.liveBarSize.width))
            }
        }
        .overlay(alignment: .top) {
            // Zamanlayıcı şeridi kameranın solunda durur; şarkı şeridiyle aynı anda görünebilir.
            if vm.showsTimerBar {
                TimerBar(notchSize: vm.notchSize, leftWidth: vm.timerLeftWidth) {
                    vm.tab = .timer
                    onOpen()
                }
                .offset(x: -vm.timerLeftWidth / 2)
                .transition(.barReveal(from: vm.notchSize.width / vm.timerBarSize.width, anchor: .trailing))
            }
        }
        // Dosya sürüklenince raf açılır; bırakılan dosyalar rafa eklenir.
        .onDrop(of: shelfEnabled ? [UTType.fileURL] : [], isTargeted: Binding(
            get: { vm.isDropTargeted },
            set: { targeted in
                vm.isDropTargeted = targeted
                if targeted { onFileDragEnter() }
            })) { providers in
            shelfEnabled && ShelfStore.shared.add(providers: providers)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(isOpen ? .islandOpen : .islandClose, value: vm.state)
        .animation(.liquid, value: vm.peekID)
        .animation(.liquid, value: vm.showsLiveActivity)
        .animation(.liquid, value: vm.showsTimerBar)
        .animation(.liquid, value: vm.miniCounterActive)
        .animation(.liquid, value: vm.showsSettings)
        .preferredColorScheme(.dark)
        .tint(Theme.glow)
        .environment(\.locale, settings.language.locale)
        // Dil ya da tema değişince tüm görünüm yeniden oluşturulsun.
        .id("\(settings.language.rawValue)-\(settings.theme.rawValue)")
    }
}

/// Kapalı çentikte, kameranın sağında duran şarkı şeridi: kapak, ekolayzer ve şarkı adı.
/// Arka planı şeffaftır; kamera kısmının siyahını ana çentik çizer, sağ taraf menü çubuğuyla kaynaşır.
private struct NowPlayingBar: View {
    let track: MediaTrack
    let notchSize: CGSize
    let rightWidth: CGFloat
    let onTap: () -> Void
    @ObservedObject private var tone = MenuBarTone.shared
    @ObservedObject private var artwork = ArtworkStore.shared

    var body: some View {
        // Vurgu rengi kapaktan; kapak henüz yüklenmediyse Spotify yeşili.
        let green = artwork.palette(for: track.artworkURL)?.accent ?? Color(red: 0.12, green: 0.84, blue: 0.38)
        let side = notchSize.height - 12
        HStack(spacing: 0) {
            Color.clear.frame(width: notchSize.width)

            HStack(spacing: 8) {
                ArtworkImage(url: track.artworkURL) {
                    Image(systemName: "music.note").font(.system(size: 10)).foregroundStyle(green)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.white.opacity(0.1))
                }
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(color: green.opacity(0.25), radius: 1.5)
                .id(track.artworkURL)
                .transition(.blurPop)

                EqualizerBars(isPlaying: track.isPlaying, color: green)
                    .scaleEffect(1.3)
                    .frame(width: 14)

                // Şerit şeffaf: yazı menü çubuğundaki diğer yazılar gibi duvar kağıdına göre koyu ya da açık olur.
                MarqueeText(text: Text(track.name).font(.system(size: 11, weight: .semibold))
                    .foregroundColor(tone.isLight ? .black.opacity(0.85) : .white))
                    .id(track.name)
                    .transition(.blurSlide(edge: .trailing))
            }
            .padding(.leading, 10)
            .padding(.trailing, 16)
            .frame(width: rightWidth, height: notchSize.height)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
        }
        .frame(height: notchSize.height)
        .animation(.liquid, value: track.artworkURL)
        .animation(.easeInOut(duration: 0.4), value: tone.isLight)
        .animation(.liquid, value: track.name)
        .animation(.easeInOut(duration: 0.6), value: artwork.palette(for: track.artworkURL))
        .help("\(track.name) — \(track.artist)")
    }
}

private struct ExpandedContent: View {
    @ObservedObject var vm: NotchViewModel
    @Namespace private var tabNamespace

    var body: some View {
        VStack(spacing: 10) {
            // Üst şerit: sekmeler fiziksel çentiğin iki yanına bölünür, böylece hiçbiri kameranın altında kalmaz.
            let split = NotchViewModel.splitTabs(vm.visibleTabs, selected: vm.tab, limit: 10)
            let tabs = split.bar
            // Sol tarafta sağdakinden bir fazla sekme olabilir; sağda pil, ayarlar ve çıkış düğmeleri de var.
            let leftTabs = Array(tabs.prefix((tabs.count + 1) / 2)), rightTabs = Array(tabs.dropFirst((tabs.count + 1) / 2))
            // Her yanın genişliği çentiğe göre hesaplanır; düğmeler sığmazsa küçülür.
            let side = max(0, (vm.openSize.width - 60 - vm.notchSize.width) / 2 - 6)
            let trailingControls: CGFloat = split.overflow.isEmpty ? 112 : 134
            let tabWidth = max(18, min(30, min(side / CGFloat(max(leftTabs.count, 1)),
                                               (side - trailingControls) / CGFloat(max(rightTabs.count, 1))) - 2))
            HStack(spacing: 0) {
                HStack(spacing: 2) {
                    ForEach(Array(leftTabs.enumerated()), id: \.element) { index, tab in
                        tabButton(tab, width: tabWidth).staggeredAppear(index, step: 0.035)
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: side)
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    ForEach(Array(rightTabs.enumerated()), id: \.element) { index, tab in
                        tabButton(tab, width: tabWidth).staggeredAppear(leftTabs.count + index, step: 0.035)
                    }
                    if !split.overflow.isEmpty {
                        Menu {
                            ForEach(split.overflow, id: \.self) { tab in
                                Button { withAnimation(.liquid) { vm.tab = tab } } label: { Label(tab.title, systemImage: tab.symbol) }
                            }
                        } label: {
                            Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(.secondary)
                                .frame(width: 22, height: vm.notchSize.height)
                        }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                        .help(L("Diğer sekmeler", "More tabs"))
                        .accessibilityLabel(L("Diğer sekmeler", "More tabs"))
                    }
                    Spacer(minLength: 4)
                    BatteryBadge()
                        .fixedSize()
                        .staggeredAppear(1)
                    Button {
                        withAnimation(.liquid) { vm.showsSettings.toggle() }
                    } label: {
                        Image(systemName: vm.showsSettings ? "xmark" : "gearshape.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(vm.showsSettings ? Theme.glow : .secondary)
                            .magicSymbolReplace()
                            .rotationEffect(.degrees(vm.showsSettings ? 90 : 0))
                            .frame(width: 22, height: vm.notchSize.height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.bouncy)
                    .hoverLift(1.15)
                    .help(vm.showsSettings ? L("Ayarları kapat", "Close settings") : L("Ayarlar", "Settings"))
                    .staggeredAppear(2)
                    Button {
                        NSApp.terminate(nil)
                    } label: {
                        Image(systemName: "power")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: vm.notchSize.height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.bouncy)
                    .hoverLift(1.15)
                    .help(L("BarTouch'tan çık", "Quit BarTouch"))
                    .staggeredAppear(3)
                }
                .frame(width: side)
            }
            .frame(height: vm.notchSize.height)

            if vm.showsSettings {
                // Panel aşağı doğru uzar; ayarlar sekmelerin altında kaydırılabilir bir liste olarak açılır.
                // Bulanıklık/ölçek efektlerinin dışında tutulur ki kaydırırken her kare yeniden çizilmesin.
                SettingsView()
                    .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .frame(maxHeight: .infinity)
                    .padding(.bottom, 14)
                    .transition(.opacity)
            } else {
                ZStack {
                Group {
                    switch vm.tab {
                    case .home: HomeTab()
                    case .launcher: LauncherTab { vm.requestClose?() }
                    case .media: MediaTab()
                    case .clipboard: ClipboardTab(onPaste: { vm.requestClose?() })
                    case .shelf: ShelfTab(isTargeted: vm.isDropTargeted)
                    case .timer: TimerTab()
                    case .tools: ToolsTab {
                        // Panel kapanınca ekranın tamamından renk seçilebilir.
                        vm.requestClose?()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { ColorPickerStore.shared.pick() }
                    }
                    case .mirror: MirrorTab()
                    case .wallpaper: WallpaperTab()
                    case .controls: ControlsTab()
                    case .mixer: MixerTab()
                    case .bluetooth: BluetoothTab()
                    }
                }
                // Her sekme aynı sabit alanı kaplar; geçiş sırasında iki sekme üst üste binse de
                // alan büyümez, panelden taşmaz.
                .frame(width: contentSize.width, height: contentSize.height)
                .id(vm.tab)
                .transition(.tabSwitch(edge: vm.tabEdge))
                }
                .frame(width: contentSize.width, height: contentSize.height)
                .clipped()
                .staggeredAppear(3, step: 0.04)
                .padding(.bottom, 14)
                .transition(.opacity)
            }
        }
        // Force Touch trackpad'de sekme değişince hafif bir tık hissi.
        .sensoryFeedback(.selection, trigger: vm.tab)
    }

    /// Sekme içeriğinin sabit alanı: panel eksi yan boşluklar, üst şerit, aradaki boşluk ve alt boşluk.
    private var contentSize: CGSize {
        CGSize(width: max(0, vm.openSize.width - 60),
               height: max(0, vm.openSize.height - vm.notchSize.height - 10 - 14))
    }

    private func tabButton(_ tab: NotchViewModel.Tab, width: CGFloat) -> some View {
        TabButton(tab: tab, isSelected: vm.tab == tab, namespace: tabNamespace,
                  width: width, height: vm.notchSize.height) {
            withAnimation(.liquid) {
                vm.tab = tab
                vm.showsSettings = false
            }
        }
    }
}

private struct TabButton: View {
    let tab: NotchViewModel.Tab
    let isSelected: Bool
    let namespace: Namespace.ID
    var width: CGFloat = 25
    /// Tıklama alanı şeridin tüm yüksekliğini kaplar; kapsül ise ortada 22 pt kalır.
    var height: CGFloat = 22
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: tab.symbol)
                .font(.system(size: 12, weight: .semibold))
                .imageScale(width < 22 ? .small : .medium)
                .foregroundStyle(isSelected ? .white : .secondary)
                .symbolEffect(.bounce, value: isSelected)
                .frame(width: width, height: 22)
                .background {
                    // Seçili sekme kapsülü sekmeler arasında kayarak geçer.
                    if isSelected {
                        SelectionCapsule()
                            .matchedGeometryEffect(id: "selectedTab", in: namespace)
                            .jelly(trigger: isSelected, amount: 1.5)
                    }
                }
                .frame(height: max(height, 22))
                .contentShape(Rectangle())
        }
        .buttonStyle(.bouncy)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .hoverLift(1.12)
        .help(tab.title)
    }
}

private struct HomeTab: View {
    var body: some View {
        HStack(spacing: 10) {
            ClockWidget().frame(width: 150).staggeredAppear(0, step: 0.06, base: 0.08)
            CalendarWidget().frame(width: 250).staggeredAppear(1, step: 0.06, base: 0.08)
            NotesWidget().staggeredAppear(2, step: 0.06, base: 0.08)
        }
    }
}

/// Seçili sekmenin arkasındaki kapsül: macOS 26+ Liquid Glass (ışığı kıran, kenarı parlayan cam),
/// öncesinde yarı saydam beyaz.
private struct SelectionCapsule: View {
    var body: some View {
        if #available(macOS 26.0, *) {
            Capsule()
                .fill(.white.opacity(0.06))
                .glassEffect(.regular.tint(Theme.deep.opacity(0.45)).interactive(), in: .capsule)
        } else {
            Capsule()
                .fill(Theme.deep.opacity(0.55))
                .overlay(Capsule().stroke(Theme.glow.opacity(0.35), lineWidth: 0.5))
        }
    }
}

/// Açık panelin arka planı: arkasındaki masaüstünü bulanıklaştıran cam ve şeklin dışına düşen gölge.
///
/// Bulanıklık AppKit'in kendi `maskImage` özelliğiyle çentik şekline kırpılır, gölge de katmanın
/// `shadowPath`'iyle çizilir. Önceki sürümde SwiftUI `clipShape` + maskeli gölge kullanılıyordu;
/// panel yeniden çizildikçe (ör. ayarlar açıkken) bulanıklık katmanı gidip geliyordu.
private struct PanelBackdrop: NSViewRepresentable {
    /// Gölgenin kesilmemesi için görünümün şeklin her yanından taşan payı.
    static let shadowRoom: CGFloat = 40

    let topRadius: CGFloat
    let bottomRadius: CGFloat
    let inset: CGFloat

    func makeNSView(context: Context) -> PanelBackdropView {
        let view = PanelBackdropView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: PanelBackdropView, context: Context) {
        view.configure(topRadius: topRadius, bottomRadius: bottomRadius, inset: inset)
    }
}

private final class PanelBackdropView: NSView {
    private let effect = NSVisualEffectView()
    private var topRadius: CGFloat = NotchView.openTopRadius
    private var bottomRadius: CGFloat = NotchView.openBottomRadius
    private var inset: CGFloat = 0
    private var lastSize: CGSize = .zero
    /// Köşeleri sabit, ortası esneyen (9 dilimli) maske. Bir kez üretilir; panel büyürken her karede
    /// yeni bir maske görüntüsü çizmek açılış animasyonunu takıltıyordu.
    private var stretchMask: NSImage?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        // Hafif, kısa bir gölge: panel arka plandan ayrılsın ama etrafında hale oluşmasın.
        layer?.shadowOpacity = 0.5
        layer?.shadowRadius = 8
        layer?.shadowOffset = CGSize(width: 0, height: -3)

        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        // Panel hiçbir zaman etkin pencere olmadığı için bulanıklık her zaman açık kalsın.
        effect.state = .active
        effect.appearance = NSAppearance(named: .darkAqua)
        addSubview(effect)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(topRadius: CGFloat, bottomRadius: CGFloat, inset: CGFloat) {
        guard topRadius != self.topRadius || bottomRadius != self.bottomRadius || inset != self.inset else { return }
        self.topRadius = topRadius
        self.bottomRadius = bottomRadius
        self.inset = inset
        lastSize = .zero
        stretchMask = nil
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let shapeRect = bounds.insetBy(dx: inset, dy: inset)
        effect.frame = shapeRect
        // Maske ve gölge yalnızca boyut değişince yeniden üretilir.
        guard shapeRect.size != lastSize, shapeRect.width > 0, shapeRect.height > 0 else { return }
        lastSize = shapeRect.size

        let shape = NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
        let local = shape.path(in: CGRect(origin: .zero, size: shapeRect.size)).cgPath
        let t = topRadius, b = bottomRadius
        let capW = t + b, capH = t + b
        if shapeRect.width >= 2 * capW + 2, shapeRect.height >= capH + 2 {
            // Köşeler sabit kalır, ortası esner: boyut değiştikçe yalnızca çerçeve güncellenir.
            if stretchMask == nil {
                let size = CGSize(width: 2 * capW + 2, height: capH + 2)
                let path = shape.path(in: CGRect(origin: .zero, size: size)).cgPath
                let image = NSImage(size: size, flipped: true) { _ in
                    NSColor.black.setFill()
                    NSBezierPath(cgPath: path).fill()
                    return true
                }
                image.capInsets = NSEdgeInsets(top: t, left: capW, bottom: b, right: capW)
                image.resizingMode = .stretch
                stretchMask = image
            }
            if effect.maskImage !== stretchMask { effect.maskImage = stretchMask }
        } else {
            // Çok küçükken (açılışın ilk karesi) şekil doğrudan çizilir.
            effect.maskImage = NSImage(size: shapeRect.size, flipped: true) { _ in
                NSColor.black.setFill()
                NSBezierPath(cgPath: local).fill()
                return true
            }
        }
        // Katman koordinatları aşağıdan yukarı: yolu çevirip şeklin bulunduğu yere taşı.
        var flip = CGAffineTransform(translationX: shapeRect.minX, y: shapeRect.minY + shapeRect.height).scaledBy(x: 1, y: -1)
        layer?.shadowPath = local.copy(using: &flip)
    }
}
