import SwiftUI

final class MinutesValue: ObservableObject {
    @Published var value = 20
}

/// Zamanlayıcı sekmesinde seçili mod; çalışan bir sayaç varsa onunla açılır.
@MainActor
final class TimerModeState: ObservableObject {
    enum Mode: String, Hashable { case timer, pomodoro, stopwatch }

    private static let key = "timer.lastMode"

    @Published var mode: Mode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: Self.key) }
    }

    init() {
        let timer = TimerController.shared
        if timer.isActive && timer.isPomodoro {
            mode = .pomodoro
        } else if Stopwatch.shared.isActive {
            mode = .stopwatch
        } else if timer.isActive {
            mode = .timer
        } else {
            mode = Mode(rawValue: UserDefaults.standard.string(forKey: Self.key) ?? "") ?? .timer
        }
    }
}

struct TimerTab: View {
    @StateObject private var state = TimerModeState()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            FlatSegmented(options: [(value: TimerModeState.Mode.timer, title: L("Zamanlayıcı", "Timer")),
                                    (value: .pomodoro, title: "Pomodoro"),
                                    (value: .stopwatch, title: L("Kronometre", "Stopwatch"))],
                          selection: $state.mode)
            ZStack {
                switch state.mode {
                case .timer: CountdownMode()
                case .pomodoro: PomodoroMode()
                case .stopwatch: StopwatchMode()
                }
            }
            .id(state.mode)
            .transition(.opacity)
            .frame(maxHeight: .infinity)
        }
        .animation(.liquid, value: state.mode)
    }
}

// MARK: - Geri sayım

private struct CountdownMode: View {
    @ObservedObject private var timer = TimerController.shared
    @StateObject private var custom = MinutesValue()
    private let presets: [Double] = [1, 3, 5, 10, 15, 30, 45, 60]

    private var running: Bool { timer.isActive && !timer.isPomodoro }

    var body: some View {
        HStack(spacing: 10) {
            WidgetCard {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack(spacing: 14) {
                        BigDial(fraction: running ? timer.fraction(at: context.date) : 0, tint: Theme.glow) {
                            if running {
                                Text(timer.text(at: context.date))
                                    .font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                                    .opacity(timer.isPaused ? 0.55 : 1)
                            } else {
                                Image(systemName: "timer").font(.system(size: 24, weight: .light)).foregroundStyle(.secondary)
                            }
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            if running {
                                Text(timer.isPaused ? L("Duraklatıldı", "Paused") : L("Geri sayım", "Counting down"))
                                    .font(.system(size: 12, weight: .semibold))
                                HStack(spacing: 4) {
                                    RoundButton(symbol: timer.isPaused ? "play.fill" : "pause.fill",
                                                label: timer.isPaused ? L("Devam et", "Resume") : L("Duraklat", "Pause"),
                                                prominent: true) { timer.togglePause() }
                                    RoundButton(symbol: "plus", label: L("1 dakika ekle", "Add 1 minute")) { timer.add(minutes: 1) }
                                    RoundButton(symbol: "stop.fill", label: L("Durdur", "Stop")) { withAnimation(.liquid) { timer.stop() } }
                                }
                            } else {
                                Text(L("Zamanlayıcı kapalı", "No timer running")).font(.system(size: 12, weight: .semibold))
                                Text(L("Sağdan bir süre seçin. Kalan süre kapalı çentiğin hemen altında görünür.",
                                       "Pick a duration. The time left shows just below the closed notch."))
                                    .font(.system(size: 10)).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 330)
            .staggeredAppear(0, step: 0.06, base: 0.06)

            WidgetCard {
                VStack(alignment: .leading, spacing: 8) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        ForEach(Array(presets.enumerated()), id: \.offset) { _, minutes in
                            Chip(title: L("\(Int(minutes)) dk", "\(Int(minutes)) min")) {
                                withAnimation(.liquid) { timer.start(minutes: minutes) }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        FlatStepper(value: $custom.value, range: 1...240, step: 1) { L("\($0) dk", "\($0) min") }
                        Spacer(minLength: 4)
                        Chip(title: L("Başlat", "Start"), symbol: "play.fill", prominent: true) {
                            withAnimation(.liquid) { timer.start(minutes: Double(custom.value)) }
                        }
                        .frame(width: 84)
                    }
                }
            }
            .staggeredAppear(1, step: 0.06, base: 0.06)
        }
    }
}

// MARK: - Pomodoro

private struct PomodoroMode: View {
    @ObservedObject private var timer = TimerController.shared
    @ObservedObject private var settings = AppSettings.shared

    private var running: Bool { timer.isActive && timer.isPomodoro }

    var body: some View {
        HStack(spacing: 10) {
            WidgetCard {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack(spacing: 14) {
                        let tint = running ? timer.phase.tint : TimerController.Phase.focus.tint
                        BigDial(fraction: running ? timer.fraction(at: context.date) : 0, tint: tint) {
                            VStack(spacing: 1) {
                                Text(running ? timer.text(at: context.date) : formatTime(Double(settings.pomodoroWork) * 60))
                                    .font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                                Text(running ? timer.phase.title : L("Odak", "Focus"))
                                    .font(.system(size: 9, weight: .medium)).foregroundStyle(tint)
                            }
                            .opacity(running && timer.isPaused ? 0.55 : 1)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            // Dört turluk döngü: biten turlar dolu, süren tur halka.
                            HStack(spacing: 6) {
                                ForEach(0..<4, id: \.self) { i in
                                    let done = running && i < timer.completedFocus % 4
                                    let current = running && i == timer.completedFocus % 4 && timer.phase == .focus
                                    Circle()
                                        .fill(done ? TimerController.Phase.focus.tint : .white.opacity(0.14))
                                        .overlay(Circle().stroke(TimerController.Phase.focus.tint, lineWidth: current ? 1.5 : 0))
                                        .frame(width: 9, height: 9)
                                }
                            }
                            Text(running ? L("\(timer.completedFocus) tur tamamlandı", "\(timer.completedFocus) rounds done")
                                         : L("4 odak turu, sonra uzun mola", "4 focus rounds, then a long break"))
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                            if running {
                                HStack(spacing: 4) {
                                    RoundButton(symbol: timer.isPaused ? "play.fill" : "pause.fill",
                                                label: timer.isPaused ? L("Devam et", "Resume") : L("Duraklat", "Pause"),
                                                prominent: true) { timer.togglePause() }
                                    RoundButton(symbol: "forward.end.fill", label: L("Sıradaki aşamaya geç", "Skip to next phase")) {
                                        withAnimation(.liquid) { timer.skip() }
                                    }
                                    RoundButton(symbol: "stop.fill", label: L("Durdur", "Stop")) { withAnimation(.liquid) { timer.stop() } }
                                }
                            } else {
                                Chip(title: L("Pomodoro'yu başlat", "Start Pomodoro"), symbol: "play.fill", prominent: true) {
                                    withAnimation(.liquid) { timer.startPomodoro() }
                                }
                                .frame(width: 150)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 330)
            .staggeredAppear(0, step: 0.06, base: 0.06)

            WidgetCard {
                // Üç süre yan yana küçük sütunlarda: dar yükseklikte de taşmaz.
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        durationColumn(L("Odak", "Focus"), "brain.head.profile", $settings.pomodoroWork, 5...90, step: 5)
                        durationColumn(L("Kısa mola", "Short break"), "cup.and.saucer.fill", $settings.pomodoroBreak, 1...30, step: 1)
                        durationColumn(L("Uzun mola", "Long break"), "sofa.fill", $settings.pomodoroLongBreak, 5...60, step: 5)
                    }
                    LabeledToggle(L("Aşamalar kendiliğinden geçsin", "Auto-advance phases"), isOn: $settings.pomodoroAutoAdvance)
                }
                .frame(maxHeight: .infinity)
            }
            .staggeredAppear(1, step: 0.06, base: 0.06)
        }
    }

    private func durationColumn(_ title: String, _ symbol: String, _ value: Binding<Int>,
                                _ range: ClosedRange<Int>, step: Int) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 9)).frame(width: 12)
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            Text(L("\(value.wrappedValue) dk", "\(value.wrappedValue) min"))
                .font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
            HStack(spacing: 4) {
                stepButton("minus", L("\(title) süresini azalt", "Decrease \(title)")) {
                    value.wrappedValue = max(range.lowerBound, value.wrappedValue - step)
                }
                .disabled(value.wrappedValue <= range.lowerBound)
                stepButton("plus", L("\(title) süresini artır", "Increase \(title)")) {
                    value.wrappedValue = min(range.upperBound, value.wrappedValue + step)
                }
                .disabled(value.wrappedValue >= range.upperBound)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func stepButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 24, height: 18)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(BouncyButtonStyle(pressedScale: 0.85))
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: - Kronometre

private struct StopwatchMode: View {
    @ObservedObject private var stopwatch = Stopwatch.shared

    var body: some View {
        HStack(spacing: 10) {
            WidgetCard {
                // Çalışırken ekranın yenileme hızında (ProMotion'da 120 Hz) salise gösterir; dururken çizim yapmaz.
                TimelineView(.animation(minimumInterval: 1.0 / 120, paused: !stopwatch.isRunning)) { context in
                    let elapsed = stopwatch.elapsed(at: context.date)
                    HStack(spacing: 14) {
                        SecondsDial(elapsed: elapsed, isRunning: stopwatch.isRunning)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(Stopwatch.format(elapsed))
                                .font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
                                .opacity(stopwatch.isRunning || !stopwatch.isActive ? 1 : 0.6)
                                .lineLimit(1).minimumScaleFactor(0.7)
                            HStack(spacing: 4) {
                                RoundButton(symbol: stopwatch.isRunning ? "pause.fill" : "play.fill",
                                            label: stopwatch.isRunning ? L("Duraklat", "Pause") : L("Başlat", "Start"),
                                            prominent: true) { stopwatch.toggle() }
                                if stopwatch.isRunning {
                                    RoundButton(symbol: "flag.fill", label: L("Tur", "Lap")) { stopwatch.lap() }
                                } else {
                                    RoundButton(symbol: "arrow.counterclockwise", label: L("Sıfırla", "Reset")) {
                                        withAnimation(.liquid) { stopwatch.reset() }
                                    }
                                    .disabled(!stopwatch.isActive)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 330)
            .staggeredAppear(0, step: 0.06, base: 0.06)

            WidgetCard {
                LapList(durations: stopwatch.lapDurations, totals: stopwatch.laps)
            }
            .staggeredAppear(1, step: 0.06, base: 0.06)
        }
    }
}

private struct LapList: View {
    let durations: [TimeInterval]
    let totals: [TimeInterval]

    var body: some View {
        if durations.isEmpty {
            VStack(spacing: 4) {
                Image(systemName: "flag").font(.system(size: 18)).foregroundStyle(.secondary)
                Text(L("Tur yok", "No laps")).font(.system(size: 11, weight: .semibold))
                Text(L("Çalışırken bayrağa basın.", "Press the flag while running."))
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // En hızlı tur yeşil, en yavaş kırmızı (en az iki turda).
            let best = durations.count > 1 ? durations.min() : nil
            let worst = durations.count > 1 ? durations.max() : nil
            ScrollView(showsIndicators: false) {
                VStack(spacing: 3) {
                    ForEach(Array(durations.enumerated().reversed()), id: \.offset) { index, lap in
                        HStack {
                            Text(L("Tur \(index + 1)", "Lap \(index + 1)")).foregroundStyle(.secondary)
                            Spacer()
                            Text(Stopwatch.format(lap))
                                .foregroundStyle(lap == best ? Color.green : lap == worst ? Color.red : Color.primary)
                            Text(Stopwatch.format(totals[index])).foregroundStyle(.tertiary).frame(width: 64, alignment: .trailing)
                        }
                        .font(.system(size: 11, weight: .medium)).monospacedDigit()
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                }
            }
        }
    }
}

// MARK: - Ortak parçalar

/// Büyük ilerleme halkası; ortasında verilen içerik.
private struct BigDial<Center: View>: View {
    let fraction: Double
    let tint: Color
    @ViewBuilder var center: Center

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.08), lineWidth: 7)
            // Süre başlamamışken halkanın tepesinde nokta kalmasın.
            Circle()
                .trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(AngularGradient(colors: [tint.opacity(0.55), tint], center: .center,
                                        startAngle: .degrees(0), endAngle: .degrees(360 * max(0.001, fraction))),
                        style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: fraction)
                .shadow(color: tint.opacity(0.35), radius: 3)
                .opacity(fraction > 0 ? 1 : 0)
            center
        }
        .frame(width: 96, height: 96)
    }
}

/// Kronometrenin saniye kadranı: 60 çizgi ve saniyeyi takip eden halka.
private struct SecondsDial: View {
    let elapsed: TimeInterval
    let isRunning: Bool

    var body: some View {
        let seconds = elapsed.truncatingRemainder(dividingBy: 60) / 60
        ZStack {
            ForEach(0..<60, id: \.self) { i in
                Rectangle()
                    .fill(.white.opacity(i % 5 == 0 ? 0.45 : 0.15))
                    .frame(width: i % 5 == 0 ? 1.5 : 1, height: i % 5 == 0 ? 6 : 3)
                    .offset(y: -42)
                    .rotationEffect(.degrees(Double(i) * 6))
            }
            Circle()
                .trim(from: 0, to: max(0.001, seconds))
                .stroke(Theme.glow, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 72, height: 72)
            // Saniye ibresi ucu.
            Circle().fill(Theme.glow)
                .frame(width: 6, height: 6)
                .offset(y: -36)
                .rotationEffect(.degrees(seconds * 360))
            Image(systemName: "stopwatch")
                .font(.system(size: 16, weight: .light))
                .foregroundStyle(isRunning ? Theme.glow : .secondary)
        }
        .frame(width: 96, height: 96)
    }
}

private struct RoundButton: View {
    let symbol: String
    let label: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(prominent ? .white : .primary)
                .frame(width: 34, height: 34)
                .background(prominent ? Theme.deep : .white.opacity(0.1), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.bouncy)
        .hoverLift(1.08)
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct Chip: View {
    let title: String
    var symbol: String? = nil
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
                Text(title).font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(prominent ? Theme.deep : .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(BouncyButtonStyle(pressedScale: 0.92))
        .hoverLift(1.04)
    }
}

// MARK: - Çentiğin altındaki küçük sayaç

/// Zamanlayıcı, Pomodoro ya da kronometre çalışırken kameranın hemen altında duran küçük sayaç.
struct MiniCounter: View {
    @ObservedObject private var timer = TimerController.shared
    @ObservedObject private var stopwatch = Stopwatch.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 4) {
                if timer.isActive {
                    // Pomodoro'da aşamanın rengi; geri sayımda zamanlayıcı simgesi.
                    if timer.isPomodoro {
                        Circle().fill(timer.phase.tint).frame(width: 5, height: 5)
                    } else {
                        Image(systemName: "timer").font(.system(size: 7.5, weight: .bold)).foregroundStyle(Theme.glow)
                    }
                    Text(timer.text(at: context.date))
                        .opacity(timer.isPaused ? 0.5 : 1)
                } else {
                    Image(systemName: "stopwatch").font(.system(size: 7.5, weight: .bold)).foregroundStyle(Theme.glow)
                    Text(Stopwatch.format(stopwatch.elapsed(at: context.date), hundredths: false))
                        .opacity(stopwatch.isRunning ? 1 : 0.5)
                }
            }
            .font(.system(size: 9.5, weight: .semibold, design: .rounded)).monospacedDigit()
            .foregroundStyle(.white.opacity(0.92))
        }
        .accessibilityElement(children: .combine)
    }
}
