import Foundation

/// Kronometre: başlat/duraklat, tur ve sıfırla. Süreyi BarTouch tutar; uygulama kapanıp açılınca kaldığı yerden sürer.
@MainActor
final class Stopwatch: ObservableObject {
    static let shared = Stopwatch()

    /// Çalışırken son başlatma anı.
    @Published private(set) var startedAt: Date?
    /// Önceki çalışma aralıklarının toplamı.
    @Published private(set) var accumulated: TimeInterval = 0
    /// Her turun bittiği andaki toplam süre (eskiden yeniye).
    @Published private(set) var laps: [TimeInterval] = []

    var isRunning: Bool { startedAt != nil }
    /// Çalışıyor ya da duraklatılmış ama sıfırlanmamış.
    var isActive: Bool { isRunning || accumulated > 0 }

    private struct Saved: Codable {
        var startedAt: Date?
        var accumulated: TimeInterval
        var laps: [TimeInterval]
    }

    private let defaults: UserDefaults
    private static let key = "stopwatch.state"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            startedAt = saved.startedAt
            accumulated = saved.accumulated
            laps = saved.laps
        }
    }

    func elapsed(at date: Date = Date()) -> TimeInterval {
        accumulated + (startedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }

    func toggle(at date: Date = Date()) {
        if let startedAt {
            accumulated += max(0, date.timeIntervalSince(startedAt))
            self.startedAt = nil
        } else {
            startedAt = date
        }
        persist()
    }

    func lap(at date: Date = Date()) {
        guard isRunning else { return }
        laps.append(elapsed(at: date))
        persist()
    }

    func reset() {
        startedAt = nil
        accumulated = 0
        laps = []
        persist()
    }

    /// Tur süreleri (her turun kendi uzunluğu), eskiden yeniye.
    var lapDurations: [TimeInterval] {
        zip(laps, [0] + laps).map { $0 - $1 }
    }

    private func persist() {
        guard isActive || !laps.isEmpty else { defaults.removeObject(forKey: Self.key); return }
        let saved = Saved(startedAt: startedAt, accumulated: accumulated, laps: laps)
        defaults.set(try? JSONEncoder().encode(saved), forKey: Self.key)
    }

    /// "01:23.45" ya da saat geçince "1:02:03.45"; `hundredths` kapalıyken salise yazılmaz.
    nonisolated static func format(_ t: TimeInterval, hundredths: Bool = true) -> String {
        let total = max(0, t)
        let cs = Int((total * 100).rounded(.down))
        let h = cs / 360_000, m = cs / 6000 % 60, s = cs / 100 % 60, c = cs % 100
        var text = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
        if hundredths { text += String(format: ".%02d", c) }
        return text
    }
}
