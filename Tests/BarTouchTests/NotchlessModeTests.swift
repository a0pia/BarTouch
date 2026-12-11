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
