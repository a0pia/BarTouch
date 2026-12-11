import AppKit
import Testing
@testable import BarTouch

struct FormatTimeTests {
    @Test(arguments: [(0.0, "0:00"), (59, "0:59"), (3600, "1:00:00"), (-5, "0:00"), (Double.nan, "0:00"), (.infinity, "0:00")])
    func formats(seconds: Double, expected: String) {
        #expect(formatTime(seconds) == expected)
    }
}

@MainActor
struct ColorHexTests {
    @Test func roundTrips() {
        #expect(ColorPickerStore.hex(ColorPickerStore.color("#1A2B3C")) == "#1A2B3C")
    }

    @Test func clampsColorsOutsideSRGB() {
        let wide = NSColor(displayP3Red: 1, green: 0, blue: 0, alpha: 1)
        #expect(ColorPickerStore.hex(wide) == "#FF0000")
    }
}

@MainActor
struct CalendarMathTests {
    @Test func gridHasSixWeeksStartingOnTheLocaleFirstWeekday() throws {
        let february = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 2, day: 1)))
        let days = CalendarService.gridDays(for: february)
        #expect(days.count == 42)
        #expect(Calendar.current.component(.weekday, from: days[0]) == Calendar.current.firstWeekday)
        #expect(days.contains(february))
    }

    @Test func relativeTimes() throws {
        let previous = AppSettings.currentLanguage
        defer { AppSettings.currentLanguage = previous }
        AppSettings.currentLanguage = .en
        let now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12)))
        func text(_ minutes: Double) -> String { CalendarWidget.relative(now.addingTimeInterval(minutes * 60), now: now) }
        #expect(text(0) == "Now")
        #expect(text(59) == "in 59 min")
        #expect(text(60) == "in 1 h")
        #expect(text(24 * 60) == "Tomorrow")
    }
}

@MainActor
struct SettingsDefaultsTests {
    @Test func emptyStoreGivesDocumentedDefaults() throws {
        let name = "BarTouchTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        #expect(settings.openMode == .hover)
        #expect(settings.dwellDuration == 1.0)
        #expect(settings.pomodoroWork == 25)
        #expect(settings.hiddenTabs == ["mirror"])
        #expect(settings.clipboardSavesHistory)
        #expect(!settings.clipboardPaused)
        #expect(settings.swipeOpensScreenshot)
    }
}

@MainActor
struct TimerControllerTests {
    func store() -> UserDefaults {
        let name = "BarTouchTests-timer-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    @Test func pausedPomodoroSurvivesARestart() {
        let defaults = store()
        let first = TimerController(defaults: defaults)
        first.startPomodoro()
        first.skip()
        first.togglePause()
        let second = TimerController(defaults: defaults)
        #expect(second.phase == .shortBreak)
        #expect(second.isPomodoro)
        #expect(second.completedFocus == 1)
        #expect(second.isPaused)
        #expect(abs(second.remaining() - first.remaining()) < 1)
        second.stop()
        #expect(!TimerController(defaults: defaults).isActive)
    }

    @Test func reportsATimerThatEndedWhileTheAppWasClosed() {
        let defaults = store()
        let first = TimerController(defaults: defaults)
        first.start(minutes: 0.001)
        Thread.sleep(forTimeInterval: 1.1)
        let second = TimerController(defaults: defaults)
        var notices: [TimerNotice] = []
        second.onFinish = { notices.append($0) }
        #expect(notices.count == 1)
        #expect(!second.isActive)
        #expect(!TimerController(defaults: defaults).isActive)
    }

    @Test func pauseKeepsTheRemainingTimeAndMinutesCanBeAdded() {
        let timer = TimerController(defaults: store())
        timer.start(minutes: 5)
        timer.togglePause()
        #expect(timer.isPaused)
        timer.add(minutes: 1)
        #expect(abs(timer.remaining() - 360) < 1)
        timer.togglePause()
        #expect(!timer.isPaused)
        timer.stop()
        #expect(!timer.isActive)
    }

    @Test func everyFourthBreakIsLong() {
        let timer = TimerController(defaults: store())
        timer.startPomodoro()
        var breaks: [TimerController.Phase] = []
        for _ in 0..<4 {
            timer.skip()
            breaks.append(timer.phase)
            timer.skip()
        }
        timer.stop()
        #expect(breaks == [.shortBreak, .shortBreak, .shortBreak, .longBreak])
    }
}

@MainActor
struct SettingsBackupTests {
    func defaults() -> UserDefaults { UserDefaults(suiteName: "BarTouchTests-backup-\(UUID().uuidString)")! }

    @Test func exportsAndRestoresEverySetting() throws {
        let source = defaults()
        let settings = AppSettings(defaults: source)
        settings.dwellDuration = 0.4
        settings.pomodoroWork = 50
        settings.clipboardPaused = true
        settings.hiddenTabs = ["mirror", "bluetooth"]
        source.set("not a setting", forKey: "somethingElse")
        let data = try AppSettings.exportSettings(from: source)

        let target = defaults()
        try AppSettings.importSettings(data, into: target)
        let restored = AppSettings(defaults: target)
        #expect(restored.dwellDuration == 0.4)
        #expect(restored.pomodoroWork == 50)
        #expect(restored.clipboardPaused)
        #expect(restored.hiddenTabs == ["mirror", "bluetooth"])
        #expect(target.object(forKey: "somethingElse") == nil)
    }

    @Test func rejectsFilesThatAreNotSettings() {
        #expect(throws: (any Error).self) { try AppSettings.importSettings(Data("[1,2]".utf8), into: defaults()) }
    }
}
