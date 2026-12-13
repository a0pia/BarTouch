import SwiftUI

struct ControlsTab: View {
    var body: some View {
        HStack(spacing: 10) {
            VolumeCard().staggeredAppear(0, step: 0.07, base: 0.08)
            KeyboardCard().frame(width: 175).staggeredAppear(1, step: 0.07, base: 0.08)
        }
    }
}

private struct VolumeCard: View {
    @ObservedObject private var audio = AudioController.shared

    private var speakerSymbol: String {
        if audio.isMuted || audio.volume == 0 { return "speaker.slash.fill" }
        return audio.volume < 0.33 ? "speaker.wave.1.fill" : audio.volume < 0.66 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }

    var body: some View {
        WidgetCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(L("Ses", "Volume"), systemImage: "speaker.wave.2").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    Text(percentText(Int((audio.volume * 100).rounded())))
                        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .contentTransition(.numericText(value: Double(audio.volume)))
                        .animation(.snappy, value: audio.volume)
                }

                HStack(spacing: 6) {
                    IconButton(symbol: speakerSymbol, label: audio.isMuted ? L("Sesi aç", "Unmute") : L("Sessize al", "Mute"), size: 13) { audio.setMuted(!audio.isMuted) }
                        .frame(width: 30)
                    FlatSlider(value: Binding(get: { Double(audio.volume) }, set: { audio.setVolume(Float($0)) }),
                               range: 0...1, step: 0.01, label: L("Ses", "Volume"))
                        .disabled(!audio.canSetVolume)
                }

                Text(L("Çıkış aygıtı", "Output device")).font(.system(size: 11)).foregroundStyle(.secondary)

                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 6)], spacing: 6) {
                        ForEach(Array(audio.outputs.enumerated()), id: \.element.id) { index, device in
                            OutputChip(device: device, isSelected: device.id == audio.currentOutput) {
                                audio.select(device)
                            }
                            .staggeredAppear(index, step: 0.04, base: 0.15)
                        }
                    }
                }
            }
        }
    }
}

private struct OutputChip: View {
    let device: AudioDevice
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: device.symbol)
                    .font(.system(size: 11))
                    .frame(width: 16)
                Text(device.name)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .foregroundStyle(isSelected ? .white : .white.opacity(0.75))
            .padding(.horizontal, 9).padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(isSelected ? Theme.deep.opacity(0.85) : .white.opacity(0.07),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            .animation(.liquidSnappy, value: isSelected)
        }
        .buttonStyle(BouncyButtonStyle(pressedScale: 0.95))
        .hoverLift(1.03)
        .help(device.name)
    }
}

private struct KeyboardCard: View {
    @ObservedObject private var keyboard = KeyboardBacklight.shared

    var body: some View {
        WidgetCard {
            if keyboard.isAvailable {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(L("Klavye ışığı", "Keyboard light"), systemImage: "light.max").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        Spacer()
                        Text(percentText(Int((keyboard.brightness * 100).rounded())))
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                            .contentTransition(.numericText(value: Double(keyboard.brightness)))
                            .animation(.snappy, value: keyboard.brightness)
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "light.min").font(.system(size: 11)).foregroundStyle(.secondary)
                        FlatSlider(value: Binding(get: { Double(keyboard.brightness) },
                                                  set: { keyboard.setBrightness(Float($0)) }),
                                   range: 0...1, step: 0.01, label: L("Klavye ışığı", "Keyboard light"))
                        Image(systemName: "light.max").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    LabeledToggle(L("Ortama göre ayarla", "Adjust automatically"),
                                  isOn: Binding(get: { keyboard.isAuto }, set: { keyboard.setAuto($0) }))
                }
            } else {
                EmptyState(symbol: "keyboard", title: L("Klavye ışığı", "Keyboard light"), detail: L("Bu Mac'te arka ışık bulunamadı.", "No keyboard backlight found on this Mac."))
            }
        }
    }
}
