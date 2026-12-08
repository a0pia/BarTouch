import SwiftUI

final class MinutesValue: ObservableObject {
    @Published var value = 20
}

struct TimerTab: View {
    @ObservedObject private var timer = TimerController.shared
    @ObservedObject private var settings = AppSettings.shared
    @StateObject private var custom = MinutesValue()

    private let presets: [Double] = [1, 3, 5, 10, 15, 30, 45, 60]

    var body: some View {
        HStack(spacing: 10) {
            WidgetCard {
                if timer.isActive { running } else { idle }
            }
            .frame(width: 290)
            .staggeredAppear(0, step: 0.07, base: 0.08)

            WidgetCard {
                VStack(alignment: .leading, spacing: 8) {
                    Label(L("Hızlı başlat", "Quick start"), systemImage: "bolt.fill")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        ForEach(Array(presets.enumerated()), id: \.offset) { index, minutes in
                            chip(L("\(Int(minutes)) dk", "\(Int(minutes)) min")) {
                                withAnimation(.liquid) { timer.start(minutes: minutes) }
                            }
                            .staggeredAppear(index, step: 0.025, base: 0.12)
                        }
                    }
                    HStack(spacing: 6) {
                        Stepper(value: $custom.value, in: 1...240) {
                            Text(L("\(custom.value) dk", "\(custom.value) min"))
                                .font(.system(size: 11, weight: .medium)).monospacedDigit()
                        }
                        .controlSize(.small)
                        Spacer(minLength: 4)
                        chip(L("Başlat", "Start"), symbol: "play.fill") {
                            withAnimation(.liquid) { timer.start(minutes: Double(custom.value)) }
                        }
                        .frame(width: 80)
                    }
                    Spacer(minLength: 0)
                    Button {
                        withAnimation(.liquid) { timer.startPomodoro() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "brain.head.profile")
                            Text("Pomodoro").fontWeight(.semibold)
                            Text(L("\(settings.pomodoroWork) dk odak · \(settings.pomodoroBreak) dk mola",
                                   "\(settings.pomodoroWork) min focus · \(settings.pomodoroBreak) min break"))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 11))
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(TimerController.Phase.focus.tint.opacity(0.28),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(BouncyButtonStyle(pressedScale: 0.96))
                    .hoverLift(1.02, highlight: false)
                }
            }
            .staggeredAppear(1, step: 0.07, base: 0.08)
        }
    }

    private var idle: some View {
        VStack(spacing: 6) {
            ProgressRing(fraction: 0, color: Theme.glow, size: 84, lineWidth: 6)
                .overlay {
                    Image(systemName: "timer").font(.system(size: 26, weight: .light)).foregroundStyle(.secondary)
                }
            Text(L("Zamanlayıcı kapalı", "No timer running")).font(.system(size: 12, weight: .semibold))
            Text(L("Sağdan bir süre seçin. Çalışırken kalan süre kapalı çentikte görünür.",
                   "Pick a duration on the right. While running, the time left shows in the closed notch."))
                .font(.system(size: 10)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var running: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 14) {
                ProgressRing(fraction: timer.fraction(at: context.date), color: timer.phase.tint, size: 112, lineWidth: 7)
                    .overlay {
                        VStack(spacing: 0) {
                            Text(timer.text(at: context.date))
                                .font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                                .contentTransition(.numericText(countsDown: true))
                                .animation(.snappy, value: timer.text(at: context.date))
                            Text(timer.phase.title).font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                        .opacity(timer.isPaused ? 0.55 : 1)
                    }
                VStack(alignment: .leading, spacing: 8) {
                    if timer.isPomodoro {
                        // Dört turluk döngüdeki konum.
                        HStack(spacing: 5) {
                            ForEach(0..<4, id: \.self) { i in
                                Circle()
                                    .fill(i < timer.completedFocus % 4 ? TimerController.Phase.focus.tint : .white.opacity(0.18))
                                    .frame(width: 7, height: 7)
                            }
                        }
                        Text(L("\(timer.completedFocus) tur tamamlandı", "\(timer.completedFocus) rounds done"))
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        IconButton(symbol: timer.isPaused ? "play.fill" : "pause.fill", size: 14) { timer.togglePause() }
                            .help(timer.isPaused ? L("Devam et", "Resume") : L("Duraklat", "Pause"))
                        IconButton(symbol: "plus", size: 12) { timer.add(minutes: 1) }
                            .help(L("1 dakika ekle", "Add 1 minute"))
                        if timer.isPomodoro {
                            IconButton(symbol: "forward.end.fill", size: 12) { withAnimation(.liquid) { timer.skip() } }
                                .help(L("Sıradaki aşamaya geç", "Skip to next phase"))
                        }
                        IconButton(symbol: "stop.fill", size: 12) { withAnimation(.liquid) { timer.stop() } }
                            .help(L("Durdur", "Stop"))
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func chip(_ title: String, symbol: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
                Text(title).font(.system(size: 11, weight: .semibold)).monospacedDigit()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(BouncyButtonStyle(pressedScale: 0.92))
        .hoverLift(1.05, highlight: false)
    }
}
