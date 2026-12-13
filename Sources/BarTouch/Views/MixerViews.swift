import SwiftUI

/// Windows'taki ses karıştırıcı gibi: solda sistem sesi, yanında sesi olan her uygulama için dikey kaydırıcı.
struct MixerTab: View {
    @ObservedObject private var mixer = AudioMixer.shared
    @ObservedObject private var audio = AudioController.shared

    var body: some View {
        WidgetCard {
            if !AudioMixer.isSupported {
                EmptyState(symbol: "slider.vertical.3",
                           title: L("macOS 14.2 gerekli", "Requires macOS 14.2"),
                           detail: L("Uygulama başına ses ayarı macOS 14.2 ve sonrasında çalışır.",
                                     "Per-app volume works on macOS 14.2 and later."))
            } else {
                HStack(alignment: .top, spacing: 10) {
                    MixerColumn(name: L("Sistem", "System"),
                                icon: Image(systemName: "macbook").resizable(),
                                isPlaying: false,
                                level: Double(audio.volume), isMuted: audio.isMuted,
                                tint: Theme.glow,
                                onChange: { audio.setVolume(Float($0)) },
                                onMute: { audio.setMuted(!audio.isMuted) })
                        .disabled(!audio.canSetVolume)

                    Rectangle().fill(.white.opacity(0.08)).frame(width: 1).padding(.vertical, 4)

                    if mixer.apps.isEmpty {
                        EmptyState(symbol: "speaker.slash",
                                   title: L("Ses çalan uygulama yok", "No apps playing sound"),
                                   detail: L("Bir uygulama ses çalınca burada kendi kaydırıcısıyla görünür.",
                                             "When an app plays sound it shows up here with its own slider."))
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 6) {
                                ForEach(Array(mixer.apps.enumerated()), id: \.element.id) { index, app in
                                    MixerColumn(name: app.name,
                                                icon: Image(nsImage: mixer.icon(for: app)).resizable(),
                                                isPlaying: app.isPlaying,
                                                level: Double(mixer.level(of: app.id)),
                                                isMuted: mixer.isMuted(app.id),
                                                tint: Theme.glow,
                                                onChange: { mixer.setLevel(Float($0), for: app.id) },
                                                onMute: { mixer.toggleMute(app.id) })
                                        .staggeredAppear(index, step: 0.03, base: 0.1)
                                }
                            }
                        }
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let failure = mixer.failure {
                        Text(failure)
                            .font(.system(size: 9)).foregroundStyle(.orange)
                            .lineLimit(2).frame(maxWidth: 360, alignment: .trailing)
                            .padding(6)
                            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                }
            }
        }
        .onAppear {
            mixer.refresh()
            audio.refresh()
        }
    }
}

/// Bir uygulamanın sütunu: simge, dikey kaydırıcı, yüzde ile sessiz düğmesi ve ad.
private struct MixerColumn: View {
    let name: String
    let icon: Image
    let isPlaying: Bool
    let level: Double
    let isMuted: Bool
    let tint: Color
    let onChange: (Double) -> Void
    let onMute: () -> Void

    var body: some View {
        VStack(spacing: 5) {
            icon
                .aspectRatio(contentMode: .fit)
                .frame(width: 22, height: 22)
                .overlay(alignment: .bottomTrailing) {
                    if isPlaying {
                        // Şu an ses çalıyor.
                        Circle().fill(.green).frame(width: 6, height: 6)
                            .overlay(Circle().stroke(.black, lineWidth: 1))
                            .offset(x: 2, y: 2)
                    }
                }
            VerticalSlider(value: isMuted ? 0 : level, tint: isMuted ? .gray : tint, label: name, onChange: onChange)
                .frame(width: 26)
                .frame(maxHeight: .infinity)
            HStack(spacing: 2) {
                Text(isMuted ? L("Sessiz", "Muted") : percentText(Int((level * 100).rounded())))
                    .font(.system(size: 9, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(isMuted ? .secondary : .primary)
                Button(action: onMute) {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(isMuted ? Color.orange : Color.secondary)
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bouncy)
                .help(isMuted ? L("Sesi aç", "Unmute") : L("Sessize al", "Mute"))
                .accessibilityLabel(isMuted ? L("\(name) sesini aç", "Unmute \(name)") : L("\(name) sessize al", "Mute \(name)"))
            }
            Text(name)
                .font(.system(size: 9)).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.tail)
                .frame(width: 64)
                .help(name)
        }
        .frame(width: 66)
    }
}

/// Aşağıdan yukarı dolan dikey kaydırıcı; sürükleyerek, tıklayarak ya da kaydırarak ayarlanır.
struct VerticalSlider: View {
    let value: Double
    var tint: Color = Theme.glow
    var label = ""
    let onChange: (Double) -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        GeometryReader { geo in
            let knob: CGFloat = 14
            let usable = max(1, geo.size.height - knob)
            let f = CGFloat(max(0, min(1, value)))
            ZStack(alignment: .bottom) {
                Capsule().fill(.white.opacity(0.12)).frame(width: 5)
                Capsule().fill(tint).frame(width: 5, height: knob / 2 + usable * f)
                Circle().fill(.white)
                    .frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                    .offset(y: -usable * f)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let raw = 1 - (drag.location.y - knob / 2) / usable
                onChange(Double(max(0, min(1, raw))))
            })
        }
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(percentText(Int((value * 100).rounded())))
        .accessibilityAdjustableAction { direction in
            onChange(max(0, min(1, value + (direction == .increment ? 0.05 : -0.05))))
        }
    }
}
