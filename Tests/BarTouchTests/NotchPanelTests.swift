import AppKit
import Testing
@testable import BarTouch

@MainActor
struct NotchPanelTests {
    @Test func doesNotTakeKeyboardFocusByDefault() {
        #expect(!NotchPanel().canBecomeKey)
    }

    @Test func onlyTextViewsAskForTheKeyboard() {
        let text = NSTextView(), child = NSView()
        text.addSubview(child)
        #expect(NotchPanel.isTextInput(text))
        #expect(NotchPanel.isTextInput(child))
        #expect(!NotchPanel.isTextInput(NSButton()))
        #expect(!NotchPanel.isTextInput(nil))
    }
}
