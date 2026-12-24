import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// No sound of any kind while the tests run.
@MainActor @Suite(.serialized) struct SilenceTests {
    @Test func nothingThatPlaysASoundIsInReach() {
        #expect(Silence.isKept)
    }
    /// AppKit answers a key that nobody takes with the alert sound. Our windows tell `Outside` instead, the one place for it, which only notes it here.
    @Test func aKeyThatNobodyTakes() async {
        let s = await Stage(vim: false)
        s.window.window.sendEvent(key("ctrl+alt+j", s.window.window))
        #expect(s.outside.notes == ["alert sound"], "\(s.outside.notes)")
        let settings = SettingsController(s.app)
        settings.window.sendEvent(key("ctrl+alt+j", settings.window))
        #expect(s.outside.notes == ["alert sound", "alert sound"], "\(s.outside.notes)")
    }
    private func key(_ text: String, _ window: NSWindow) -> NSEvent { Press.event(KeyChord(text)!, in: window)! }
}
