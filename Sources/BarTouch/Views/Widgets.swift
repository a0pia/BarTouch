import SwiftUI
import IOKit.ps

// MARK: - Ortak kart

struct WidgetCard<Content: View>: View {
    /// Kartın arkasında, kart şekline kırpılarak çizilen isteğe bağlı katman (ör. kapak renkleri).
    var backdrop: AnyView? = nil
    @ViewBuilder var content: Content
    @StateObject private var hovering = ViewFlag()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        content
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.white.opacity(hovering.on ? 0.11 : 0.08), in: shape)
            .background {
                if let backdrop {
                    backdrop.clipShape(shape).transition(.opacity)
                }
            }
            .overlay(
                shape.stroke(LinearGradient(colors: [.white.opacity(hovering.on ? 0.28 : 0.06), .clear],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
            )
            .scaleEffect(hovering.on ? 1.012 : 1)
            .animation(.liquidSnappy, value: hovering.on)
            .onHover { hovering.on = $0 }
    }
}

// MARK: - Saat

struct ClockWidget: View {
    var body: some View {
        WidgetCard {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 4) {
                    // AM/PM ayrı ve küçük yazılır: dar kartta "10:26 PM" sığmayınca "PM" ikiye bölünüp
                    // alt satıra kayıyordu. Saat tek satırda kalır, gerekirse biraz küçülür.
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(context.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                            .font(.system(size: 34, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .contentTransition(.numericText())
                            .animation(.liquid, value: context.date)
                        if let period = Self.dayPeriod(context.date) {
                            Text(period)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                                .fixedSize()
                        }
                    }
                    Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
    }

    /// Uygulama dili 12 saat biçimi kullanıyorsa "AM"/"PM", kullanmıyorsa nil.
    private static func dayPeriod(_ date: Date) -> String? {
        let pattern = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: appLocale) ?? ""
        guard pattern.contains("a") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = appLocale
        return Calendar.current.component(.hour, from: date) < 12 ? formatter.amSymbol : formatter.pmSymbol
    }
}

// MARK: - Pil

struct BatteryInfo: Equatable {
    var level: Int = 100
    var isCharging = false

    static func read() -> BatteryInfo {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return BatteryInfo()
        }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let charging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
            return BatteryInfo(level: current * 100 / max, isCharging: charging)
        }
        return BatteryInfo()
    }

    var symbol: String {
        if isCharging { return "battery.100percent.bolt" }
        switch level {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    var tint: Color {
        if isCharging { return .green }
        return level <= 20 ? .red : .white
    }
}

/// Pil durumunu 30 sn'de bir okuyup tüm görünümlerle paylaşır.
@MainActor
final class BatteryMonitor: ObservableObject {
    static let shared = BatteryMonitor()

    @Published private(set) var info = BatteryInfo.read()
    private var timer: Timer?

    private init() {
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.info = .read() }
        }
    }
}

struct BatteryBadge: View {
    @ObservedObject private var battery = BatteryMonitor.shared

    var body: some View {
        let info = battery.info
        HStack(spacing: 4) {
            Text("%\(info.level)").font(.system(size: 11, weight: .medium)).monospacedDigit()
                .contentTransition(.numericText(value: Double(info.level)))
            Image(systemName: info.symbol).foregroundStyle(info.tint)
                .breathing(isActive: info.isCharging)
        }
        .foregroundStyle(.secondary)
    }
}

struct BatteryWidget: View {
    @ObservedObject private var battery = BatteryMonitor.shared

    var body: some View {
        let info = battery.info
        WidgetCard {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: info.symbol)
                    .font(.system(size: 26))
                    .foregroundStyle(info.tint)
                    .breathing(isActive: info.isCharging)
                Text("%\(info.level)")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(info.level)))
                Text(info.isCharging ? L("Şarj oluyor", "Charging") : L("Pil", "Battery"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .animation(.liquid, value: info)
        }
        .frame(width: 110)
    }
}

// MARK: - Notlar

struct NotesWidget: View {
    @AppStorage("quickNotes") private var notes = ""

    var body: some View {
        WidgetCard {
            VStack(alignment: .leading, spacing: 6) {
                Label(L("Hızlı not", "Quick note"), systemImage: "note.text")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                TextEditor(text: $notes)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
            }
        }
    }
}
