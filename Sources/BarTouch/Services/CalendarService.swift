import AppKit
import EventKit
import SwiftUI

struct UpcomingEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: Color
    let location: String?
    /// Görüntülü toplantı bağlantısı (Zoom, Meet, Teams, Webex, FaceTime).
    let joinURL: URL?

    func isHappening(at date: Date) -> Bool { start <= date && end > date }
}

/// Yaklaşan etkinlik için çentikte gösterilen uyarı.
struct CalendarAlert: Equatable {
    let id: String
    let title: String
    let start: Date
    let color: Color
    let joinURL: URL?
}

/// Bugünün ve yarının etkinliklerini EventKit'ten okur; yaklaşan etkinlik için uyarı verir.
@MainActor
final class CalendarService: ObservableObject {
    static let shared = CalendarService()

    @Published private(set) var status = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var events: [UpcomingEvent] = []
    /// Aylık görünümde gösterilen ay (ayın ilk günü).
    @Published private(set) var month = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
    /// Aylık görünüm için gün başı → o günkü etkinliklerin renkleri.
    @Published private(set) var dayMarks: [Date: [Color]] = [:]

    /// Her yenilemede artar; görünümler önbelleklerini buna göre tazeler.
    @Published private(set) var revision = 0

    var onAlert: ((CalendarAlert) -> Void)?

    private let store = EKEventStore()
    private var alerted: Set<String> = []
    private var lastRefresh = Date.distantPast
    private var timer: Timer?
    private var started = false

    var hasAccess: Bool { status == .fullAccess }
    var isDenied: Bool { status == .denied || status == .restricted }

    func start() {
        guard !started else { return }
        started = true
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated { CalendarService.shared.refresh() }
        }
        // Gece yarısı (ay geçişi dahil) görünen ay ve "bugün" hemen güncellensin.
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                CalendarService.shared.showMonth(offset: 0)
                CalendarService.shared.refresh()
            }
        }
        refresh()
        let t = Timer(timeInterval: 30, repeats: true) { _ in
            MainActor.assumeIsolated {
                let service = CalendarService.shared
                if Date().timeIntervalSince(service.lastRefresh) > 300 { service.refresh() }
                service.checkAlerts()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func requestAccess() {
        store.requestFullAccessToEvents { _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let service = CalendarService.shared
                    service.status = EKEventStore.authorizationStatus(for: .event)
                    Log.calendar.info("Takvim izni: \(service.status.rawValue, privacy: .public)")
                    service.refresh()
                }
            }
        }
    }

    func refreshIfNeeded() {
        if Date().timeIntervalSince(lastRefresh) > 60 { refresh() }
    }

    func refresh() {
        status = EKEventStore.authorizationStatus(for: .event)
        guard hasAccess else { events = []; return }
        lastRefresh = Date()
        let now = Date()
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(172_800)
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-3600), end: end, calendars: nil)
        let found = store.events(matching: predicate)
            .filter { $0.endDate > now && $0.status != .canceled }
            .sorted { ($0.isAllDay ? 1 : 0, $0.startDate) < ($1.isAllDay ? 1 : 0, $1.startDate) }
            .prefix(8)
            .map { e in
                UpcomingEvent(id: (e.eventIdentifier ?? UUID().uuidString) + "\(e.startDate.timeIntervalSince1970)",
                              title: e.title ?? L("(Başlıksız)", "(Untitled)"),
                              start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
                              color: Color(nsColor: e.calendar?.color ?? .systemBlue),
                              location: e.location,
                              joinURL: Self.joinURL(e))
            }
        let list = Array(found)
        if list != events { events = list }
        revision += 1
        // Başlamış etkinliklerin uyarı kaydı birikmesin.
        alerted.formIntersection(list.filter { $0.start > now }.map(\.id))
        loadMonthMarks()
        checkAlerts()
    }

    // MARK: - Aylık görünüm

    func showMonth(offset: Int) {
        let calendar = Calendar.current
        let target = offset == 0
            ? calendar.dateInterval(of: .month, for: Date())?.start
            : calendar.date(byAdding: .month, value: offset, to: month)
        guard let target else { return }
        month = target
        loadMonthMarks()
    }

    /// Ayın ızgarasında görünen 6 haftalık aralıktaki etkinlikleri günlere dağıtır.
    private func loadMonthMarks() {
        guard hasAccess else { dayMarks = [:]; return }
        let calendar = Calendar.current
        let days = Self.gridDays(for: month)
        guard let first = days.first, let last = days.last,
              let end = calendar.date(byAdding: .day, value: 1, to: last) else { return }
        var marks: [Date: [Color]] = [:]
        for event in store.events(matching: store.predicateForEvents(withStart: first, end: end, calendars: nil))
            where event.status != .canceled {
            var day = calendar.startOfDay(for: max(event.startDate, first))
            let stop = min(event.endDate, end)
            // Birden çok güne yayılan etkinlik her güne işaretlenir.
            repeat {
                let color = Color(nsColor: event.calendar?.color ?? .systemBlue)
                if (marks[day]?.count ?? 0) < 3 { marks[day, default: []].append(color) }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            } while day < stop
        }
        if marks != dayMarks { dayMarks = marks }
    }

    /// Belirli bir günün etkinlikleri (aylık görünümde güne tıklanınca).
    func events(on day: Date) -> [UpcomingEvent] {
        guard hasAccess else { return [] }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .filter { $0.status != .canceled }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
            .map { e in
                UpcomingEvent(id: (e.eventIdentifier ?? UUID().uuidString) + "\(e.startDate.timeIntervalSince1970)",
                              title: e.title ?? L("(Başlıksız)", "(Untitled)"),
                              start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
                              color: Color(nsColor: e.calendar?.color ?? .systemBlue),
                              location: e.location, joinURL: Self.joinURL(e))
            }
    }

    /// Ayın ızgarası: haftanın ilk gününden başlayan 42 gün.
    static func gridDays(for month: Date) -> [Date] {
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: month)
        let lead = (weekday - calendar.firstWeekday + 7) % 7
        guard let start = calendar.date(byAdding: .day, value: -lead, to: month) else { return [] }
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    /// Sıradaki zamanlı etkinlik ayarlardaki süre kadar yaklaşınca bir kez uyarı verir.
    private func checkAlerts() {
        let minutes = AppSettings.shared.calendarAlertMinutes
        guard minutes > 0 else { return }
        let now = Date()
        for event in events where !event.isAllDay && event.start > now
            && event.start.timeIntervalSince(now) <= Double(minutes) * 60 && !alerted.contains(event.id) {
            alerted.insert(event.id)
            onAlert?(CalendarAlert(id: event.id, title: event.title, start: event.start,
                                   color: event.color, joinURL: event.joinURL))
            break
        }
    }

    func openCalendarApp() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
    }

    private static let meetingHosts = ["zoom.us", "meet.google.com", "teams.microsoft.com",
                                       "teams.live.com", "webex.com", "facetime.apple.com"]
    private static let urlPattern = try? NSRegularExpression(pattern: #"https://[^\s<>"]+"#, options: .caseInsensitive)

    /// Metinlerdeki ilk gerçek toplantı bağlantısı. Alan adı `URL.host`'un sonundan doğrulanır:
    /// `zoom.us` yalnızca sorguda ya da yolda geçen sahte bağlantılar "Katıl" düğmesine dönüşmez.
    static func meetingURL(in texts: [String]) -> URL? {
        for text in texts {
            let range = NSRange(text.startIndex..., in: text)
            for match in urlPattern?.matches(in: text, range: range) ?? [] {
                guard let r = Range(match.range, in: text),
                      let url = URL(string: String(text[r])),
                      url.scheme?.lowercased() == "https",
                      let host = url.host?.lowercased() else { continue }
                if meetingHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
            }
        }
        return nil
    }

    private static func joinURL(_ event: EKEvent) -> URL? {
        meetingURL(in: [event.url?.absoluteString, event.location, event.notes].compactMap { $0 })
    }
}
