import Testing
@testable import BarTouch

@MainActor
struct NotchlessModeTests {
    func hides(_ mode: AppSettings.NotchlessMode, notch: Bool = false,
               state: NotchViewModel.State = .closed, peek: Bool = false) -> Bool {
        NotchViewModel.hidesIdleShape(mode: mode, hasNotch: notch, state: state, hasPeek: peek)
    }

    @Test func realNotchIsNeverHidden() {
        #expect(!hides(.hidden, notch: true))
    }

    @Test func alwaysModeShowsTheShape() {
        #expect(!hides(.always))
    }

    @Test func onHoverModeAppearsUnderTheMouse() {
        #expect(hides(.onHover))
        #expect(!hides(.onHover, state: .hovering))
    }

    @Test func notificationsAndOpenPanelStayVisible() {
        #expect(!hides(.hidden, peek: true))
        #expect(!hides(.hidden, state: .open))
        #expect(hides(.hidden))
    }
}

@MainActor
struct TabOverflowTests {
    typealias Tab = NotchViewModel.Tab

    @Test func fewTabsAllFitInTheBar() {
        let split = NotchViewModel.splitTabs(Array(Tab.allCases.prefix(10)), selected: .home, limit: 10)
        #expect(split.bar.count == 10)
        #expect(split.overflow.isEmpty)
    }

    @Test func extraTabsMoveToTheMenu() {
        let split = NotchViewModel.splitTabs(Tab.allCases, selected: .home, limit: 10)
        #expect(split.bar.count == 9)
        #expect(split.overflow.count == 2)
        #expect(split.bar + split.overflow == Tab.allCases)
    }

    @Test func theSelectedTabAlwaysStaysInTheBar() {
        let split = NotchViewModel.splitTabs(Tab.allCases, selected: .bluetooth, limit: 10)
        #expect(split.bar.contains(.bluetooth))
        #expect(split.bar.count == 9)
        #expect(Set(split.bar + split.overflow) == Set(Tab.allCases))
    }
}
