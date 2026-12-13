@preconcurrency import SwiftUI

// Bu makinede @State makrosu derlenmediği için küçük görünüm durumları ObservableObject ile tutulur.
final class ViewFlag: ObservableObject {
    @Published var on = false
}

// MARK: - Hareket politikası

/// "Hareketi azalt", Düşük Güç modu ve ayarlardaki animasyon yoğunluğunu birleştirir.
/// `reduceMotion` açıkken kayma/büyüme gibi hareketler yerine kısa solmalar kullanılır;
/// `playful` kapalıyken jöle esnemesi olmaz; `allowsAmbient` kapalıyken sürekli dönen süsler
/// (ışık halkası, parıltı, hareketli degrade) durur.
@MainActor
final class MotionPolicy: ObservableObject {
    static let shared = MotionPolicy()

    @Published private(set) var systemReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    @Published private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// Ayarlardaki animasyon yoğunluğu (AppSettings tarafından atanır).
    @Published var level: AppSettings.MotionLevel = .full

    var reduceMotion: Bool { systemReduceMotion || level == .minimal }
    var playful: Bool { !reduceMotion && level == .full }
    var allowsAmbient: Bool { playful && !lowPower }

    private init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                MotionPolicy.shared.systemReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
        }
        NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                MotionPolicy.shared.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        }
    }
}

// MARK: - Sıvı yaylar

extension Animation {
    // Değerler, Dynamic Island tarzı çentik uygulamalarının (boring.notch vb.) kullandığı yaylardan.
    /// Ana hareket: hafif taşan, yarıda kesilince akıcı devam eden yay.
    static let liquid = Animation.spring(response: 0.42, dampingFraction: 0.8, blendDuration: 0)
    /// Küçük öğeler için daha çevik yay.
    static let liquidSnappy = Animation.interactiveSpring(response: 0.32, dampingFraction: 0.76, blendDuration: 0)
    /// Kapanma gibi sakin hareketler için taşmasız yay.
    static let liquidSoft = Animation.spring(response: 0.45, dampingFraction: 1.0, blendDuration: 0)

    /// Çentiğin panele dönüşmesi (genişlik ve yükseklik birlikte).
    static let islandOpen = Animation.spring(response: 0.42, dampingFraction: 0.8, blendDuration: 0)
    /// Panelin çentiğe geri dönmesi; taşma yok.
    static let islandClose = Animation.spring(response: 0.45, dampingFraction: 1.0, blendDuration: 0)
}

// MARK: - Jöle titreşimi

private struct JellyValues {
    var x = 1.0
    var y = 1.0
}

/// Tetikleyici değiştiğinde öğeyi bir damla gibi yatayda esnetip dikeyde sıkıştırır.
private struct Jelly<Trigger: Equatable & SendableMetatype>: ViewModifier {
    let trigger: Trigger
    var amount: Double
    @ObservedObject private var motion = MotionPolicy.shared

    func body(content: Content) -> some View {
        let amount = motion.playful ? self.amount : 0
        return content.keyframeAnimator(initialValue: JellyValues(), trigger: trigger) { view, v in
            view.scaleEffect(x: v.x, y: v.y, anchor: .top)
        } keyframes: { _ in
            // Yalnızca dikeyde: yandan esneme yok, aşağı doğru uzayıp yerine oturur
            // (negatif miktarda yukarı toplanır).
            KeyframeTrack(\.y) {
                SpringKeyframe(1 + 0.05 * amount, duration: 0.2)
                SpringKeyframe(1 - 0.02 * amount, duration: 0.22)
                SpringKeyframe(1.0, duration: 0.4, spring: .smooth)
            }
        }
    }
}

extension View {
    func jelly<T: Equatable & SendableMetatype>(trigger: T, amount: Double = 1) -> some View {
        modifier(Jelly(trigger: trigger, amount: amount))
    }
}

// MARK: - Görünürken kademeli belirme

/// Panelin açıldığı an. Kademeli belirme yalnızca açılıştan hemen sonra eklenen öğelerde oynar;
/// sekme değiştirirken kartlar bir an kaybolup tek tek geri gelmesin.
@MainActor
enum PanelAppearance {
    static var openedAt = Date.distantPast
    static var isOpening: Bool { Date().timeIntervalSince(openedAt) < 0.35 }
}

/// Başlangıçta görünür mü: açılış sırasında eklenen öğe gizli başlar ve kademeli belirir;
/// sonradan eklenen (sekme değişimi) öğe doğrudan görünür başlar.
final class AppearFlag: ObservableObject {
    @Published var on: Bool
    @MainActor init() { on = !PanelAppearance.isOpening }
}

/// Panel açılırken eklenen öğe verilen gecikmeyle yukarıdan kayıp solarak belirir.
private struct StaggeredAppear: ViewModifier {
    let delay: Double
    @StateObject private var shown = AppearFlag()
    @ObservedObject private var motion = MotionPolicy.shared

    func body(content: Content) -> some View {
        // "Hareketi azalt" açıkken yalnızca solarak belirir.
        let moves = !motion.reduceMotion && !shown.on
        return content
            .opacity(shown.on ? 1 : 0)
            // Üstten kısa bir kaymayla yerine oturur; öğeler sırayla gelir. Ölçekleme yok ki
            // sekme değişirken kartların boyutu oynamasın.
            .offset(y: moves ? -10 : 0)
            // Bulanıklık yok: panel açılırken onlarca öğeye aynı anda bulanıklık uygulamak
            // ekran dışı çizim geçişleri demek ve açılışta takılmaya yol açıyordu.
            .onAppear {
                guard !shown.on else { return }
                let animation: Animation = motion.reduceMotion ? .easeOut(duration: 0.2)
                    : .liquid.delay(delay)
                withAnimation(animation) { shown.on = true }
            }
    }
}

extension View {
    func staggeredAppear(_ index: Int, step: Double = 0.05, base: Double = 0.04) -> some View {
        modifier(StaggeredAppear(delay: base + Double(index) * step))
    }
}

// MARK: - Bulanık geçiş

private struct BlurModifier: ViewModifier {
    let radius: CGFloat
    // Yarıçap 0 iken bulanıklık filtresi hiç eklenmez (boşta ek çizim geçişi olmasın).
    func body(content: Content) -> some View { content.blur(radius: radius < 0.01 ? 0 : radius) }
}

extension AnyTransition {
    /// Bulanıklaşarak, hafif ölçeklenerek ve yana kayarak gelip giden geçiş.
    static func blurSlide(edge: Edge) -> AnyTransition {
        .asymmetric(
            insertion: .modifier(active: BlurModifier(radius: 6), identity: BlurModifier(radius: 0))
                .combined(with: .opacity)
                .combined(with: .offset(x: edge == .leading ? -40 : edge == .trailing ? 40 : 0,
                                        y: edge == .bottom ? 12 : edge == .top ? -12 : 0))
                .combined(with: .scale(scale: 0.94)),
            removal: .modifier(active: BlurModifier(radius: 6), identity: BlurModifier(radius: 0))
                .combined(with: .opacity)
                .combined(with: .scale(scale: 1.04))
        )
    }

    /// Dynamic Island içerik geçişi: çentik büyürken içerik belirir, üstten hafifçe kayıp biraz
    /// büyüyerek yerine oturur; kapanırken hızla küçülüp söner (içerik çentiğe "emilir").
    static var islandContent: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: IslandModifier(progress: 0), identity: IslandModifier(progress: 1))
                .animation(.islandOpen.delay(0.04)),
            removal: .modifier(active: IslandModifier(progress: 0, removal: true), identity: IslandModifier(progress: 1, removal: true))
                .animation(.easeIn(duration: 0.14))
        )
    }

    /// Sekme değişimi: boyut değişmez (ölçekleme yok); yeni sekme geçiş yönünden kısa bir kaymayla
    /// bulanıklıktan netleşir, eskisi ters yöne kayarak söner.
    static func tabSwitch(edge: Edge) -> AnyTransition {
        let dx: CGFloat = edge == .leading ? -24 : 24
        // Bulanıklık yok: iki sekmeyi aynı anda bulanıklaştırmak geçişi takıltıyordu.
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: dx)),
            removal: .opacity.combined(with: .offset(x: -dx))
        )
    }

    static var blurPop: AnyTransition {
        .modifier(active: BlurModifier(radius: 8), identity: BlurModifier(radius: 0))
            .combined(with: .opacity)
            .combined(with: .scale(scale: 0.8, anchor: .top))
    }
}

private struct IslandModifier: ViewModifier {
    let progress: CGFloat
    var removal = false

    func body(content: Content) -> some View {
        // Bulanıklık yok: bütün panel içeriğine bulanıklık uygulamak her karede ekran dışı çizim
        // demek ve açılışı takıltıyordu. Ölçek + kayma + solma GPU'da ucuzdur, 120 Hz akar.
        content
            .scaleEffect(removal ? 0.94 + 0.06 * progress : 0.9 + 0.1 * progress, anchor: .top)
            .offset(y: (1 - progress) * (removal ? -6 : -14))
            .opacity(progress)
    }
}

// MARK: - Şerit açılışı

/// Şeridi kameranın bir kenarından dışa doğru akarak açar; içeriği bulanıklıktan netleştirir.
private struct BarReveal: ViewModifier {
    let progress: CGFloat
    let from: CGFloat
    var anchor: UnitPoint = .leading

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: from + (1 - from) * progress, y: 1, anchor: anchor)
            .blur(radius: (1 - progress) * 4)
            .opacity(progress < 0.05 ? 0 : 1)
    }
}

extension AnyTransition {
    /// `from`: başlangıçta görünen genişlik oranı (kamera genişliği / şerit genişliği).
    /// `anchor`: şeridin sabit kalan kenarı (sağa açılan şerit için .leading, sola açılan için .trailing).
    static func barReveal(from: CGFloat, anchor: UnitPoint = .leading) -> AnyTransition {
        .modifier(active: BarReveal(progress: 0, from: from, anchor: anchor),
                  identity: BarReveal(progress: 1, from: from, anchor: anchor))
    }
}

// MARK: - Basınca yaylanan düğme

struct BouncyButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.86

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .animation(.spring(response: 0.3, dampingFraction: 0.55, blendDuration: 0.15), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == BouncyButtonStyle {
    static var bouncy: BouncyButtonStyle { BouncyButtonStyle() }
}

// MARK: - Üzerine gelince büyüme

private struct HoverLift: ViewModifier {
    var scale: CGFloat
    @StateObject private var hovering = ViewFlag()

    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering.on ? scale : 1)
            .animation(.liquidSnappy, value: hovering.on)
            .onHover { hovering.on = $0 }
    }
}

extension View {
    func hoverLift(_ scale: CGFloat = 1.08) -> some View {
        modifier(HoverLift(scale: scale))
    }
}

// MARK: - Bekleme göstergesi

/// Fare çentikte beklerken altta soldan sağa dolan parlak çizgi; dolunca panel açılır.
struct DwellIndicator: View {
    let duration: Double

    var body: some View {
        Capsule()
            // Tema renkleri: koyu kenarlar, ortada siyah çentikte seçilsin diye parlak ton.
            .fill(LinearGradient(colors: [Theme.deep, Theme.glow, Theme.deep],
                                 startPoint: .leading, endPoint: .trailing))
            .frame(height: 2)
            .shadow(color: Theme.glow.opacity(0.4), radius: 1)
            .keyframeAnimator(initialValue: 0.0, repeating: true) { view, progress in
                view.scaleEffect(x: progress, y: 1, anchor: .center)
                    .opacity(0.4 + 0.6 * progress)
            } keyframes: { _ in
                CubicKeyframe(1.0, duration: duration)
                // Panel açılınca gösterge zaten kaybolur; uzun bekleme tekrarı önler.
                LinearKeyframe(1.0, duration: 60)
            }
    }
}

// MARK: - Sıvı damla

/// Çentiğin altından sarkan, beklendikçe büyüyüp aşağı inen sıvı damla.
/// Bulanıklaştırılıp keskin bir eşikten geçirilen şekiller birbirine yapışık bir sıvı gibi görünür.
struct LiquidDrop: View {
    let duration: Double

    var body: some View {
        Color.clear
            .keyframeAnimator(initialValue: 0.0, repeating: true) { _, progress in
                DropCanvas(progress: progress)
            } keyframes: { _ in
                CubicKeyframe(1.0, duration: duration)
                LinearKeyframe(1.0, duration: 60)
            }
    }
}

private struct DropCanvas: View {
    let progress: Double

    var body: some View {
        Canvas { context, size in
            let blur: CGFloat = 5
            // Bulanıklık şekli her yönde ~2×blur büyütür; damla bu payın içinde kalmalı ki kesilmesin.
            let margin = blur * 2 + 1
            context.addFilter(.alphaThreshold(min: 0.5, color: .black))
            context.addFilter(.blur(radius: blur))
            context.drawLayer { layer in
                // Çentiğin alt kenarıyla birleşen gövde (üst kenar çentiğin içinde kalır).
                let neckWidth = min(size.width - 2 * margin, 44)
                let neck = CGRect(x: (size.width - neckWidth) / 2, y: 0, width: neckWidth, height: 12)
                layer.fill(Path(roundedRect: neck, cornerRadius: 6), with: .color(.black))

                let maxR = min(10, (size.width - 2 * margin) / 2)
                let r = 4 + (maxR - 4) * progress
                let lowest = size.height - margin - 2 * maxR
                let y = 3 + (lowest - 3) * progress
                layer.fill(Path(ellipseIn: CGRect(x: size.width / 2 - r, y: y, width: 2 * r, height: 2 * r)),
                           with: .color(.black))
            }
        }
        .shadow(color: Theme.glow.opacity(0.1 + 0.2 * progress), radius: 1.5)
    }
}

// MARK: - Ekolayzer

/// Çalarken dalgalanan, dururken sönen küçük ekolayzer çubukları.
/// Her çubuk kendi süresinde sonsuz gidip gelen bir animasyonla oynar; Core Animation yürüttüğü için
/// her karede SwiftUI gövdesi yeniden hesaplanmaz (eski TimelineView sürümü saniyede 120 kez hesaplıyordu).
struct EqualizerBars: View {
    let isPlaying: Bool
    var color: Color = .white
    var barCount = 4
    @StateObject private var started = ViewFlag()
    @ObservedObject private var motion = MotionPolicy.shared

    private static let durations = [0.42, 0.58, 0.36, 0.5, 0.46]

    var body: some View {
        let animate = isPlaying && started.on && !motion.reduceMotion
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(0..<barCount, id: \.self) { i in
                Capsule()
                    .fill(color)
                    .frame(width: 2, height: 10)
                    .scaleEffect(y: animate ? 1 : (isPlaying ? 0.55 : 0.2), anchor: .bottom)
                    .animation(animate
                               ? .easeInOut(duration: Self.durations[i % Self.durations.count])
                                    .repeatForever(autoreverses: true).delay(Double(i) * 0.08)
                               : .easeOut(duration: 0.25),
                               value: animate)
            }
        }
        .frame(height: 10, alignment: .bottom)
        .onAppear { started.on = true }
    }
}

// MARK: - Kayan yazı

final class MarqueeWidth: ObservableObject {
    @Published var value: CGFloat = 0
}

/// Sığarsa sabit duran, sığmazsa kısa bir beklemeden sonra sonsuz döngüyle kayan tek satır yazı.
/// Kayma Core Animation'ın yürüttüğü sonsuz bir doğrusal animasyondur; her karede gövde yeniden
/// hesaplanmaz (kapalı çentikteki şarkı adı müzik çaldıkça sürekli kayar).
struct MarqueeText: View {
    let text: Text
    var gap: CGFloat = 28
    /// Saniyedeki kayma (pt).
    var speed: Double = 28
    var pause: Double = 1.6
    @StateObject private var textWidth = MarqueeWidth()
    @ObservedObject private var motion = MotionPolicy.shared

    var body: some View {
        GeometryReader { geo in
            let w = textWidth.value
            let scrolls = w > geo.size.width + 0.5 && !motion.reduceMotion
            Group {
                if scrolls {
                    MarqueeTrack(text: text, travel: w + gap, gap: gap, speed: speed, pause: pause)
                        .id(w)
                } else {
                    text.fixedSize()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .mask {
                // Kayarken kenarlarda yumuşak solma.
                LinearGradient(stops: [.init(color: scrolls ? .clear : .black, location: 0),
                                       .init(color: .black, location: 0.08),
                                       .init(color: .black, location: 0.92),
                                       .init(color: scrolls ? .clear : .black, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
        }
        .frame(height: 16)
        .background {
            text.fixedSize().hidden()
                .background(GeometryReader { g in
                    Color.clear
                        .onAppear { textWidth.value = g.size.width }
                        .onChange(of: g.size.width) { _, new in textWidth.value = new }
                })
        }
        .clipped()
    }
}

/// Yazının iki kopyasını yan yana koyup bir kopya genişliği kadar sonsuz kaydırır; döngü dikişsizdir.
private struct MarqueeTrack: View {
    let text: Text
    let travel: CGFloat
    let gap: CGFloat
    let speed: Double
    let pause: Double
    @StateObject private var running = ViewFlag()

    var body: some View {
        HStack(spacing: gap) {
            text.fixedSize()
            text.fixedSize()
        }
        .offset(x: running.on ? -travel : 0)
        .animation(running.on
                   ? .linear(duration: Double(travel) / speed).delay(pause).repeatForever(autoreverses: false)
                   : nil,
                   value: running.on)
        .onAppear { running.on = true }
    }
}

// MARK: - Parlama süpürmesi

/// İçeriğin üzerinden tekrar tekrar geçen ışık şeridi.
struct Shimmer: ViewModifier {
    var period: Double = 2.4
    @ObservedObject private var motion = MotionPolicy.shared

    func body(content: Content) -> some View {
        content.overlay {
            if motion.allowsAmbient {
                shine(content)
            }
        }
    }

    private func shine(_ content: Content) -> some View {
        Group {
            GeometryReader { geo in
                LinearGradient(colors: [.clear, .white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: geo.size.width * 0.4)
                    .keyframeAnimator(initialValue: -0.5, repeating: true) { view, x in
                        view.offset(x: geo.size.width * x)
                    } keyframes: { _ in
                        LinearKeyframe(1.2, duration: period * 0.6)
                        LinearKeyframe(1.2, duration: period * 0.4)
                    }
            }
            .mask(content)
            .allowsHitTesting(false)
        }
    }
}

extension View {
    func shimmer(period: Double = 2.4) -> some View { modifier(Shimmer(period: period)) }
}

// MARK: - Harf harf belirme (TextRenderer, macOS 15+)

/// Yazının her glifini soldan sağa sırayla, aşağıdan ve bulanıklıktan gelerek çizer.
@available(macOS 15.0, *)
struct GlyphWaveRenderer: TextRenderer, Animatable {
    /// 0: hiç görünmüyor, 1: tamamen görünüyor.
    var progress: Double
    /// Son glifin başlama gecikmesi, toplam sürenin oranı olarak.
    var spread = 0.55

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let slices = layout.flatMap { line in line.flatMap { run in run } }
        let count = Double(max(slices.count - 1, 1))
        for (i, slice) in slices.enumerated() {
            let start = Double(i) / count * spread
            let p = max(0, min(1, (progress - start) / (1 - spread)))
            if p <= 0 { continue }
            var copy = context
            copy.opacity = p
            copy.translateBy(x: 0, y: (1 - p) * 7)
            if p < 1 { copy.addFilter(.blur(radius: (1 - p) * 3)) }
            copy.draw(slice)
        }
    }
}

@available(macOS 15.0, *)
private struct GlyphWaveTransition: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.textRenderer(GlyphWaveRenderer(progress: phase.isIdentity ? 1 : 0))
    }
}

extension View {
    /// macOS 15+ harf harf dalga geçişi; daha eski sürümlerde verilen geçiş.
    @ViewBuilder
    func glyphWaveTransition(fallback: AnyTransition) -> some View {
        if #available(macOS 15.0, *), !MotionPolicy.shared.reduceMotion {
            transition(GlyphWaveTransition())
        } else {
            transition(fallback)
        }
    }
}

// MARK: - Yeni SF Symbols efektleri (sürüme göre)

extension View {
    /// Simge değişince macOS 15+ "sihirli" geçişle (ortak parçalar yerinde kalır), öncesinde düz değişir.
    @ViewBuilder
    func magicSymbolReplace() -> some View {
        if #available(macOS 15.0, *) {
            contentTransition(.symbolEffect(.replace.magic(fallback: .downUp.byLayer)))
        } else {
            contentTransition(.symbolEffect(.replace))
        }
    }

    /// Şarj olurken nefes alır gibi büyüyüp küçülür (macOS 15+), öncesinde yanıp söner.
    @ViewBuilder
    func breathing(isActive: Bool) -> some View {
        if #available(macOS 15.0, *) {
            symbolEffect(.breathe.pulse.byLayer, options: .repeat(.continuous), isActive: isActive)
        } else {
            symbolEffect(.pulse, isActive: isActive)
        }
    }
}
