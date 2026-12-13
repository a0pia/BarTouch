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
        let field = NSTextField()
        field.isEditable = false
        #expect(!NotchPanel.isTextInput(field))
        field.isEditable = true
        #expect(NotchPanel.isTextInput(field))
        #expect(!NotchPanel.isTextInput(nil))
    }
}
