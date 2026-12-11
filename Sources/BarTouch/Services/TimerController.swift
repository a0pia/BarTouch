import AppKit
import SwiftUI
import UserNotifications

/// Zamanlayıcı bitince çentikten düşen bildirim.
struct TimerNotice: Equatable {
    let id = UUID()
    var title: String
    var detail: String
    var symbol: String
    var tint: Color
}

/// Geri sayım ve Pomodoro. Süreyi BarTouch kendisi tutar; görünümler `remaining(at:)` ile okur.
@MainActor
final class TimerController: ObservableObject {
    static let shared = TimerController()

    enum Phase: String, Codable, Equatable {
        case countdown, focus, shortBreak, longBreak

        var title: String {
            switch self {
            case .countdown: return L("Zamanlayıcı", "Timer")
            case .focus: return L("Odak", "Focus")
            case .shortBreak: return L("Kısa mola", "Short break")
            case .longBreak: return L("Uzun mola", "Long break")
            }
        }

        var symbol: String {
            switch self {
            case .countdown: return "timer"
            case .focus: return "brain.head.profile"
            case .shortBreak, .longBreak: return "cup.and.saucer.fill"
            }
        }

        var tint: Color {
            switch self {
            case .countdown: return Theme.glow
            case .focus: return Theme.glow
            case .shortBreak, .longBreak: return .green
            }
        }
    }

    @Published private(set) var phase: Phase = .countdown
    @Published private(set) var total: TimeInterval = 0
    /// Çalışırken bitiş anı.
    @Published private(set) var endsAt: Date?
    /// Duraklatılmışken kalan süre.
    @Published private(set) var pausedRemaining: TimeInterval?
    @Published private(set) var isPomodoro = false
    /// Tamamlanan odak turları.
    @Published private(set) var completedFocus = 0

    var onFinish: ((TimerNotice) -> Void)? {
        didSet {
            // Uygulama kapalıyken biten süre, dinleyici bağlanınca bildirilir.
            if let notice = missedNotice, let onFinish {
                missedNotice = nil
                onFinish(notice)
            }
        }
    }
    private var missedNotice: TimerNotice?

    var isActive: Bool { endsAt != nil || pausedRemaining != nil }
    var isPaused: Bool { pausedRemaining != nil }

    private var tick: Timer?
    private let settings = AppSettings.shared

    private struct Saved: Codable {
        var phase: Phase
        var total: TimeInterval
        var endsAt: Date?
        var pausedRemaining: TimeInterval?
        var isPomodoro: Bool
        var completedFocus: Int
    }

    private let defaults: UserDefaults
    private static let stateKey = "timer.state"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        restore()
    }

    private func persist() {
        guard isActive else { defaults.removeObject(forKey: Self.stateKey); return }
        let saved = Saved(phase: phase, total: total, endsAt: endsAt, pausedRemaining: pausedRemaining,
                          isPomodoro: isPomodoro, completedFocus: completedFocus)
        defaults.set(try? JSONEncoder().encode(saved), forKey: Self.stateKey)
    }

    private func restore() {
        guard let data = defaults.data(forKey: Self.stateKey),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        if let end = saved.endsAt, end <= Date() {
            missedNotice = TimerNotice(title: L("Süre doldu", "Time's up"),
                                       detail: L("Uygulama kapalıyken süre doldu", "Ended while BarTouch was closed"),
                                       symbol: "bell.fill", tint: Theme.glow)
            defaults.removeObject(forKey: Self.stateKey)
            return
        }
        phase = saved.phase
        total = saved.total
        endsAt = saved.endsAt
        pausedRemaining = saved.pausedRemaining
        isPomodoro = saved.isPomodoro
        completedFocus = saved.completedFocus
        if endsAt != nil { schedule() }
    }

    func remaining(at date: Date = Date()) -> TimeInterval {
        if let pausedRemaining { return pausedRemaining }
        guard let endsAt else { return 0 }
        return max(0, endsAt.timeIntervalSince(date))
    }

    /// Geçen sürenin oranı (halka dolar).
    func fraction(at date: Date = Date()) -> Double {
        guard total > 0 else { return 0 }
        return 1 - remaining(at: date) / total
    }

    func text(at date: Date = Date()) -> String { formatTime(remaining(at: date).rounded(.up)) }

    // MARK: - Komutlar

    func start(minutes: Double) {
        isPomodoro = false
        begin(.countdown, seconds: minutes * 60)
    }

    func startPomodoro() {
        isPomodoro = true
        completedFocus = 0
        begin(.focus, seconds: duration(of: .focus))
    }

    func togglePause() {
        if let paused = pausedRemaining {
            endsAt = Date().addingTimeInterval(paused)
            pausedRemaining = nil
            schedule()
        } else if endsAt != nil {
            pausedRemaining = remaining()
            endsAt = nil
            tick?.invalidate()
        }
        persist()
    }

    func add(minutes: Double) {
        let extra = minutes * 60
        total += extra
        if let endsAt { self.endsAt = endsAt.addingTimeInterval(extra) }
        if let paused = pausedRemaining { pausedRemaining = paused + extra }
        persist()
    }

    func stop() {
        tick?.invalidate()
        endsAt = nil
        pausedRemaining = nil
        isPomodoro = false
        total = 0
        persist()
    }

    /// Pomodoro'da sıradaki aşamaya atlar.
    func skip() {
        guard isPomodoro else { stop(); return }
        advance(announce: false)
    }

    // MARK: - İç işleyiş

    private func duration(of phase: Phase) -> TimeInterval {
        switch phase {
        case .countdown: return total
        case .focus: return Double(settings.pomodoroWork) * 60
        case .shortBreak: return Double(settings.pomodoroBreak) * 60
        case .longBreak: return Double(settings.pomodoroLongBreak) * 60
        }
    }

    private func begin(_ phase: Phase, seconds: TimeInterval) {
        self.phase = phase
        total = max(1, seconds)
        endsAt = Date().addingTimeInterval(total)
        pausedRemaining = nil
        schedule()
        persist()
    }

    private func schedule() {
        tick?.invalidate()
        // `.common`: menü, modal pencere ya da kaydırıcı sürüklenirken de çalışsın.
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let endsAt = self.endsAt, endsAt <= Date() { self.finished() }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        tick = t
    }

    private func finished() {
        tick?.invalidate()
        NSSound(named: "Glass")?.play()
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        if isPomodoro {
            advance(announce: true)
        } else {
            let notice = TimerNotice(title: L("Süre doldu", "Time's up"),
                                     detail: L("\(formatTime(total)) zamanlayıcı bitti", "\(formatTime(total)) timer finished"),
                                     symbol: "bell.fill", tint: Theme.glow)
            stop()
            notifySystem(notice)
            onFinish?(notice)
        }
    }

    private func advance(announce: Bool) {
        let next: Phase
        if phase == .focus {
            completedFocus += 1
            next = completedFocus % 4 == 0 ? .longBreak : .shortBreak
        } else {
            next = .focus
        }
        if announce {
            let detail = next == .focus
                ? L("Sıradaki: \(settings.pomodoroWork) dk odak", "Next: \(settings.pomodoroWork) min focus")
                : L("\(phase.title) bitti · \(next.title) zamanı", "\(phase.title) done · time for a \(next.title.lowercased())")
            let notice = TimerNotice(title: next == .focus ? L("Mola bitti", "Break's over") : L("Tur tamam!", "Round complete!"),
                                     detail: detail, symbol: next.symbol, tint: next.tint)
            notifySystem(notice)
            onFinish?(notice)
        }
        if settings.pomodoroAutoAdvance || !announce {
            begin(next, seconds: duration(of: next))
        } else {
            // Otomatik geçiş kapalıysa sıradaki aşama duraklatılmış olarak hazır bekler.
            phase = next
            total = duration(of: next)
            endsAt = nil
            pausedRemaining = total
            persist()
        }
    }

    /// Çentik görünmüyorsa (ör. harici ekranda çalışırken) sistem bildirimi de gönderilebilir.
    private func notifySystem(_ notice: TimerNotice) {
        guard settings.timerSystemNotification, Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.detail
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: notice.id.uuidString,
                                                                     content: content, trigger: nil))
    }
}
