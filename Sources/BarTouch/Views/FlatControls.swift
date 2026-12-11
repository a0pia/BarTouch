import SwiftUI

// Panelin içinde kullanılan düz, temaya uyan denetimler. Tamamen SwiftUI ile çizilir:
// AppKit denetimlerinin (NSSegmentedControl, NSSwitch, NSSlider) koyu panelde farklı görünmesi ve
// odak almayan pencerede tuhaf davranması önlenir; hepsi tema renginde ve aynı yükseklikte olur.

/// Seçenekler arasında kayan vurgulu düz seçici.
struct FlatSegmented<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let selected = option.value == selection
                Button {
                    withAnimation(.liquidSnappy) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.system(size: 11, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? .white : .secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .frame(maxWidth: .infinity)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Theme.deep)
                                    .matchedGeometryEffect(id: "segment", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// Düz aç/kapa anahtarı.
struct FlatToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            withAnimation(.liquidSnappy) { isOn.toggle() }
        } label: {
            Capsule()
                .fill(isOn ? Theme.glow : .white.opacity(0.16))
                .frame(width: 34, height: 20)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(.white)
                        .frame(width: 16, height: 16)
                        .padding(2)
                        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? L("Açık", "On") : L("Kapalı", "Off"))
    }
}

/// Düz kaydırıcı: ince iz, tema renginde dolgu, beyaz tutamaç.
struct FlatSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0.05
    var tint: Color?
    /// VoiceOver'ın okuduğu ad.
    var label = ""
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        GeometryReader { geo in
            let span = range.upperBound - range.lowerBound
            let f = CGFloat((value - range.lowerBound) / span)
            let knob: CGFloat = 14
            let usable = geo.size.width - knob
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12)).frame(height: 4)
                Capsule().fill(tint ?? Theme.glow).frame(width: knob / 2 + usable * f, height: 4)
                Circle().fill(.white)
                    .frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                    .offset(x: usable * f)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let raw = Double((drag.location.x - knob / 2) / max(usable, 1)) * span + range.lowerBound
                let stepped = (raw / step).rounded() * step
                set(stepped)
            })
        }
        .frame(height: 20)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(percentText(Int(((value - range.lowerBound) / (range.upperBound - range.lowerBound) * 100).rounded())))
        .accessibilityAdjustableAction { direction in
            let delta = (range.upperBound - range.lowerBound) / 16
            set(direction == .increment ? value + delta : value - delta)
        }
    }

    private func set(_ new: Double) {
        value = min(range.upperBound, max(range.lowerBound, new))
    }
}

/// Solda adı, sağda düz anahtar.
struct LabeledToggle: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            FlatToggle(isOn: $isOn).accessibilityLabel(title)
        }
    }
}

/// − değer + düğmeleri.
struct FlatStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    let label: (Int) -> String

    var body: some View {
        HStack(spacing: 0) {
            button("minus") { value = max(range.lowerBound, value - step) }
                .disabled(value <= range.lowerBound)
            Text(label(value))
                .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                .frame(minWidth: 54)
                .contentTransition(.numericText(value: Double(value)))
                .animation(.snappy, value: value)
            button("plus") { value = min(range.upperBound, value + step) }
                .disabled(value >= range.upperBound)
        }
        .padding(2)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func button(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(BouncyButtonStyle(pressedScale: 0.85))
    }
}

/// Düz, küçük metin düğmesi.
struct FlatButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(prominent ? Theme.deep : .white.opacity(0.09),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}
