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
        let id = appLocale.identifier
        let symbols: (am: String, pm: String)?
        if let cached = periodCache[id] {
            symbols = cached
        } else {
            let pattern = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: appLocale) ?? ""
            let formatter = DateFormatter()
            formatter.locale = appLocale
            symbols = pattern.contains("a") ? (formatter.amSymbol, formatter.pmSymbol) : nil
            periodCache[id] = .some(symbols)
        }
        guard let symbols else { return nil }
        return Calendar.current.component(.hour, from: date) < 12 ? symbols.am : symbols.pm
    }

    private static var periodCache: [String: (am: String, pm: String)?] = [:]
}

// MARK: - Pil

struct BatteryInfo: Equatable {
    var level: Int
    var isCharging = false

    /// Pili olmayan Mac'lerde (mini, iMac, Studio) nil.
    static func read() -> BatteryInfo? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let charging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
            return BatteryInfo(level: current * 100 / max, isCharging: charging)
        }
        return nil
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

/// Pil durumunu güç kaynağı değişince okuyup tüm görünümlerle paylaşır.
@MainActor
final class BatteryMonitor: ObservableObject {
    static let shared = BatteryMonitor()

    @Published private(set) var info = BatteryInfo.read()

    private init() {
        if let source = IOPSNotificationCreateRunLoopSource({ _ in
            MainActor.assumeIsolated { BatteryMonitor.shared.update() }
        }, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    private func update() {
        let new = BatteryInfo.read()
        if new != info { info = new }
    }
}

struct BatteryBadge: View {
    @ObservedObject private var battery = BatteryMonitor.shared

    var body: some View {
        if let info = battery.info {
            HStack(spacing: 4) {
                Text(percentText(info.level)).font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .contentTransition(.numericText(value: Double(info.level)))
                Image(systemName: info.symbol).foregroundStyle(info.tint)
                    .breathing(isActive: info.isCharging)
            }
            .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Notlar

struct NotesWidget: View {
    @ObservedObject private var store = NotesStore.shared

    var body: some View {
        WidgetCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Label(L("Hızlı not", "Quick note"), systemImage: "note.text")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 2)
                    if store.notes.count > 1 {
                        button("chevron.left", L("Önceki not", "Previous note")) { store.select(offset: -1) }
                        Text("\(store.index + 1)/\(store.notes.count)").font(.system(size: 10)).monospacedDigit()
                            .foregroundStyle(.tertiary)
                        button("chevron.right", L("Sonraki not", "Next note")) { store.select(offset: 1) }
                    }
                    button("plus", L("Yeni not", "New note")) { store.add() }
                    button("square.and.arrow.up", L("Markdown olarak kaydet", "Save as Markdown")) { store.exportCurrent() }
                    button("trash", L("Notu sil", "Delete note")) { store.deleteCurrent() }
                }
                TextEditor(text: Binding(get: { store.current.text }, set: { store.update($0) }))
                    .id(store.current.id)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .overlay(alignment: .topLeading) {
                        if store.current.text.isEmpty {
                            Text(L("Bir şeyler yazın…", "Write something…"))
                                .font(.system(size: 13)).foregroundStyle(.tertiary)
                                .padding(.leading, 5).allowsHitTesting(false)
                        }
                    }
            }
        }
    }

    private func button(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).frame(width: 18, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bouncy).foregroundStyle(.secondary).help(help).accessibilityLabel(help)
    }
}
