import SwiftUI

/// Takvim kartında seçili gün ve ay değişiminin yönü.
final class CalendarSelection: ObservableObject {
    @Published var day: Date? { didSet { reload() } }
    /// Seçili günün etkinlikleri; her çizimde EventKit'e sorulmaz.
    @Published private(set) var dayEvents: [UpcomingEvent] = []

    func reload() {
        MainActor.assumeIsolated { dayEvents = day.map { CalendarService.shared.events(on: $0) } ?? [] }
    }
    var monthEdge: Edge = .trailing
}

struct CalendarWidget: View {
    @ObservedObject private var calendar = CalendarService.shared
    @AppStorage("calendar.showsMonth") private var showsMonth = true
    @StateObject private var selection = CalendarSelection()

    var body: some View {
        WidgetCard {
            VStack(alignment: .leading, spacing: 6) {
                header
                if showsMonth && selection.day == nil {
                    MonthGrid(selection: selection)
                        .transition(.blurSlide(edge: .leading))
                } else {
                    listContent
                        .transition(.blurSlide(edge: .trailing))
                }
            }
            .animation(.liquid, value: showsMonth)
            .animation(.liquid, value: selection.day)
            .onChange(of: calendar.revision) { selection.reload() }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            if let day = selection.day {
                Button { selection.day = nil } label: {
                    Label(day.formatted(.dateTime.day().month(.wide).weekday(.abbreviated).locale(appLocale)), systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help(L("Aya dön", "Back to month"))
            } else if showsMonth {
                Text(calendar.month.formatted(.dateTime.month(.wide).year().locale(appLocale)))
                    .font(.system(size: 12, weight: .semibold))
                    .contentTransition(.interpolate)
                Spacer(minLength: 2)
                monthButton("chevron.left", L("Önceki ay", "Previous month")) {
                    selection.monthEdge = .leading
                    calendar.showMonth(offset: -1)
                }
                monthButton("smallcircle.filled.circle", L("Bu ay", "This month")) {
                    selection.monthEdge = .trailing
                    calendar.showMonth(offset: 0)
                }
                monthButton("chevron.right", L("Sonraki ay", "Next month")) {
                    selection.monthEdge = .trailing
                    calendar.showMonth(offset: 1)
                }
            } else {
                Label(L("Sıradaki", "Up next"), systemImage: "calendar")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            }
            if selection.day != nil || !showsMonth { Spacer(minLength: 2) }
            // Ay ↔ liste geçişi.
            Button {
                selection.day = nil
                showsMonth.toggle()
            } label: {
                Image(systemName: showsMonth ? "list.bullet" : "calendar")
                    .font(.system(size: 11, weight: .semibold))
                    .magicSymbolReplace()
                    .frame(width: 20, height: 16)
            }
            .buttonStyle(.bouncy).foregroundStyle(.secondary)
            .help(showsMonth ? L("Sıradaki etkinlikler", "Upcoming events") : L("Aylık görünüm", "Month view"))
        }
    }

    private func monthButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.liquid) { action() }
        } label: {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold)).frame(width: 16, height: 16)
        }
        .buttonStyle(.bouncy).foregroundStyle(.secondary).help(help)
    }

    // MARK: - Liste

    @ViewBuilder private var listContent: some View {
        if !calendar.hasAccess {
            VStack(alignment: .leading, spacing: 6) {
                Text(calendar.isDenied
                     ? L("Takvim izni kapalı. Sistem Ayarları › Gizlilik › Takvimler'den açabilirsiniz.",
                         "Calendar access is off. Turn it on in System Settings › Privacy › Calendars.")
                     : L("Etkinliklerinizi görmek ve başlamadan önce çentikte hatırlatılmak için takvime bağlanın.",
                         "Connect your calendar to see events and get a reminder in the notch before they start."))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !calendar.isDenied {
                    Button(L("Takvime bağlan", "Connect calendar")) { calendar.requestAccess() }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                }
            }
        } else if selection.day != nil {
            dayList(selection.dayEvents)
        } else if calendar.events.isEmpty {
            EmptyState(symbol: "calendar.badge.checkmark", title: L("Takvim boş", "All clear"),
                       detail: L("Bugün ve yarın etkinlik yok.", "Nothing today or tomorrow."))
        } else {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                VStack(alignment: .leading, spacing: 6) {
                    if let first = calendar.events.first {
                        featured(first, now: context.date)
                    }
                    ForEach(calendar.events.dropFirst().prefix(2)) { event in
                        compact(event)
                    }
                }
            }
            .animation(.liquid, value: calendar.events.map(\.id))
        }
    }

    private func dayList(_ events: [UpcomingEvent]) -> some View {
        Group {
            if events.isEmpty {
                EmptyState(symbol: "calendar", title: L("Etkinlik yok", "No events"),
                           detail: L("Bu gün boş.", "This day is free."))
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                            HStack(alignment: .top, spacing: 7) {
                                Capsule().fill(event.color).frame(width: 3, height: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(event.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                                    Text(timeRange(event)).font(.system(size: 9)).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                if let url = event.joinURL {
                                    Button(L("Katıl", "Join")) { NSWorkspace.shared.open(url) }
                                        .buttonStyle(.borderedProminent).tint(event.color).controlSize(.mini)
                                }
                            }
                            .staggeredAppear(min(index, 6), step: 0.03, base: 0.05)
                        }
                    }
                }
            }
        }
    }

    private func featured(_ event: UpcomingEvent, now: Date) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Capsule().fill(event.color).frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(.system(size: 12, weight: .semibold)).lineLimit(2)
                Text(timeRange(event, showsDay: true)).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    Text(event.isHappening(at: now) ? L("Şimdi", "Now") : Self.relative(event.start, now: now))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(event.color)
                    if let url = event.joinURL {
                        Button(L("Katıl", "Join")) { NSWorkspace.shared.open(url) }
                            .buttonStyle(.borderedProminent).tint(event.color).controlSize(.mini)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .onTapGesture { calendar.openCalendarApp() }
    }

    private func compact(_ event: UpcomingEvent) -> some View {
        HStack(spacing: 6) {
            Circle().fill(event.color).frame(width: 6, height: 6)
            Text(event.title).font(.system(size: 10)).lineLimit(1)
            Spacer(minLength: 2)
            Text(event.isAllDay ? L("Tüm gün", "All day") : event.start.appTime)
                .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private func timeRange(_ event: UpcomingEvent, showsDay: Bool = false) -> String {
        if event.isAllDay { return L("Tüm gün", "All day") }
        let day = showsDay && !Calendar.current.isDateInToday(event.start)
            ? event.start.formatted(.dateTime.weekday(.wide).locale(appLocale)) + " " : ""
        return day + event.start.appTime + "–" + event.end.appTime
    }

    /// "23 dk sonra", "2 sa 5 dk sonra", "yarın".
    static func relative(_ date: Date, now: Date) -> String {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 0 { return L("Şimdi", "Now") }
        if minutes < 60 { return L("\(minutes) dk sonra", "in \(minutes) min") }
        if !Calendar.current.isDate(date, inSameDayAs: now) { return L("Yarın", "Tomorrow") }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? L("\(h) sa sonra", "in \(h) h") : L("\(h) sa \(m) dk sonra", "in \(h) h \(m) min")
    }
}

// MARK: - Ay ızgarası

private struct MonthGrid: View {
    @ObservedObject var selection: CalendarSelection
    @ObservedObject private var calendar = CalendarService.shared
    @Environment(\.locale) private var locale

    private var weekdaySymbols: [String] {
        var cal = Calendar.current
        cal.locale = locale
        let symbols = cal.veryShortStandaloneWeekdaySymbols
        // Haftanın ilk günü ızgarayla aynı kaynaktan (sistem takvimi) alınır; yerel ayar değişince
        // firstWeekday de değiştiği için başlıklar günlerden bir sütun kayıyordu.
        let first = Calendar.current.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    var body: some View {
        let days = CalendarService.gridDays(for: calendar.month)
        let cal = Calendar.current
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol).font(.system(size: 8, weight: .semibold)).foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: columns, spacing: 1) {
                ForEach(days, id: \.self) { day in
                    DayCell(day: day,
                            inMonth: cal.isDate(day, equalTo: calendar.month, toGranularity: .month),
                            isToday: cal.isDateInToday(day),
                            marks: calendar.dayMarks[cal.startOfDay(for: day)] ?? []) {
                        selection.day = day
                    }
                }
            }
            .id(calendar.month)
            .transition(.blurSlide(edge: selection.monthEdge))
        }
        .animation(.liquid, value: calendar.month)
    }
}

private struct DayCell: View {
    let day: Date
    let inMonth: Bool
    let isToday: Bool
    let marks: [Color]
    let onTap: () -> Void
    @StateObject private var hovering = ViewFlag()

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 1) {
                Text("\(Calendar.current.component(.day, from: day))")
                    .font(.system(size: 10, weight: isToday ? .bold : .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? Color.white : inMonth ? Color.primary : Color.white.opacity(0.28))
                    .frame(width: 18, height: 15)
                    .background {
                        if isToday {
                            Circle().fill(Theme.deep)
                                .overlay(Circle().stroke(Theme.glow, lineWidth: 0.8))
                        } else if hovering.on {
                            Circle().fill(.white.opacity(0.14))
                        }
                    }
                HStack(spacing: 1.5) {
                    ForEach(Array(marks.enumerated()), id: \.offset) { _, color in
                        Circle().fill(color).frame(width: 3, height: 3)
                    }
                }
                .frame(height: 3)
                .opacity(inMonth ? 1 : 0.4)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(BouncyButtonStyle(pressedScale: 0.85))
        .onHover { hovering.on = $0 }
        .animation(.liquidSnappy, value: hovering.on)
    }
}
