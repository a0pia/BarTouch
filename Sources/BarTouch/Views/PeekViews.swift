import SwiftUI

// MARK: - İlerleme halkası

/// Dolan halka; `fraction` nil ise döner.
struct ProgressRing: View {
    let fraction: Double?
    var color: Color = Theme.glow
    var size: CGFloat = 14
    var lineWidth: CGFloat = 2

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.22), lineWidth: lineWidth)
            if let fraction {
                Circle()
                    .trim(from: 0, to: max(0.001, min(1, fraction)))
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: fraction)
            } else {
                TimelineView(.animation) { context in
                    Circle()
                        .trim(from: 0, to: 0.3)
                        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(context.date.timeIntervalSinceReferenceDate * 360))
                }
            }
        }
        .frame(width: size, height: size)
        .shadow(color: color.opacity(0.25), radius: 1)
    }
}

/// Kapalı çentik bildirimlerinin ortak yerleşimi: kameranın altındaki satır.
private struct PeekRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 8) { content }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 18)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}

// MARK: - Ses / parlaklık

struct LevelPeek: View {
    let reading: LevelReading

    private var tint: NSColor {
        if reading.kind == .volume && reading.muted { return .systemGray }
        return Theme.current.glowNS
    }

    var body: some View {
        let level = reading.muted ? 0 : Double(reading.level)
        PeekRow {
            Image(systemName: reading.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(nsColor: tint))
                .magicSymbolReplace()
                .frame(width: 20)
                .animation(.liquidSnappy, value: reading.symbol)
            // Çubuk sürüklenerek ya da tıklanarak ayarlanır.
            GeometryReader { geo in
                LiquidLevelBar(level: level, tint: tint)
                    .frame(width: geo.size.width)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                        // Shader'daki iç boşluk: kalınlığın yarısı + 4 pt.
                        let inset: CGFloat = 7
                        let f = (drag.location.x - inset) / max(1, geo.size.width - 2 * inset)
                        LevelMonitor.shared.set(reading.kind, to: Float(max(0, min(1, f))))
                    })
            }
            .frame(height: 16)
            .frame(maxWidth: .infinity)
            .help(L("Sürükleyerek ayarlayın", "Drag to adjust"))
            Text(reading.muted ? L("Sessiz", "Muted") : "\(Int((level * 100).rounded()))")
                .font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText(value: level))
                .animation(.snappy, value: level)
                .frame(width: reading.muted ? 42 : 26, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(reading.title) \(Int((level * 100).rounded()))%")
    }
}

// MARK: - Takvim uyarısı

struct CalendarPeek: View {
    let alert: CalendarAlert

    var body: some View {
        PeekRow {
            Image(systemName: "calendar")
                .foregroundStyle(alert.color)
                .symbolEffect(.bounce, options: .repeat(2), value: alert.id)
            VStack(alignment: .leading, spacing: 0) {
                Text(alert.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(CalendarWidget.relative(alert.start, now: context.date) + " · "
                         + alert.start.appTime)
                        .font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let url = alert.joinURL {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Text(L("Katıl", "Join"))
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(alert.color.opacity(0.85), in: Capsule())
                }
                .buttonStyle(.bouncy)
            }
        }
    }
}

// MARK: - Zamanlayıcı bitti

struct TimerPeek: View {
    let notice: TimerNotice

    var body: some View {
        PeekRow {
            Image(systemName: notice.symbol)
                .foregroundStyle(notice.tint)
                .symbolEffect(.bounce, options: .repeat(3), value: notice.id)
            VStack(alignment: .leading, spacing: 0) {
                Text(notice.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                    .shimmer(period: 1.6)
                Text(notice.detail).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Kapalı çentikteki zamanlayıcı şeridi

/// Kameranın solunda: dolan halka ve kalan süre. Arka planı şeffaftır, menü çubuğuyla kaynaşır.
struct TimerBar: View {
    let notchSize: CGSize
    let leftWidth: CGFloat
    let onTap: () -> Void
    @ObservedObject private var timer = TimerController.shared
    @ObservedObject private var tone = MenuBarTone.shared

    private var textColor: Color { tone.isLight ? .black.opacity(0.85) : .white }

    var body: some View {
        HStack(spacing: 0) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HStack(spacing: 7) {
                    Spacer(minLength: 0)
                    ProgressRing(fraction: timer.fraction(at: context.date), color: timer.phase.tint)
                        .overlay {
                            if timer.isPaused {
                                Image(systemName: "pause.fill").font(.system(size: 6, weight: .heavy))
                                    .foregroundStyle(timer.phase.tint)
                            }
                        }
                    Text(timer.text(at: context.date))
                        .font(.system(size: 12, weight: .bold, design: .rounded)).monospacedDigit()
                        .foregroundColor(textColor.opacity(timer.isPaused ? 0.55 : 1))
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: timer.text(at: context.date))
                }
            }
            .padding(.trailing, 12)
            .frame(width: leftWidth, height: notchSize.height)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)

            Color.clear.frame(width: notchSize.width)
        }
        .frame(height: notchSize.height)
        .animation(.easeInOut(duration: 0.4), value: tone.isLight)
        .help("\(timer.phase.title) — \(timer.text())")
    }
}
