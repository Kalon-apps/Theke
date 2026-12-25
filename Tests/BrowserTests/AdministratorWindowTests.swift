import BrowserCore
import Foundation
import TestFolders
import Testing
@testable import Browser
@testable import FileWorker

/// Items of the administrator in a window. In place of macOS's window stands one that asks nobody.
@MainActor @Suite struct AdministratorWindowTests {
    private func stage() async -> (Stage, StandInWindow) {
        let t = TestFolder.ordinary(), window = StandInWindow()
        t.file("Downloads/Numbers.app/x", "n"); t.mode("Downloads/Numbers.app", 0o1755)
        let s = await Stage(t, config: "[general]\nfile_changes = true\n", at: "Downloads", vim: false)
        s.app.changes.worker.administrator = window
        s.app.changes.worker.hand.isForeign = { $0.mode & 0o1000 != 0 }
        s.pane.shown.select(rows: [s.rows.firstIndex(of: "Numbers.app")!])
        return (s, window)
    }
    @Test func toTheTrashAndBack() async {
        let (s, window) = await stage()
        window.isAgreed = false
        await s.press("cmd+backspace")
        #expect(s.question == nil && s.status == "Stopped. Nothing was changed" && s.has("Downloads/Numbers.app/x"), "\(s.status)")
        window.isAgreed = true
        await s.press("cmd+backspace")
        #expect(s.has(".Trash/Numbers.app/x") && !s.has("Downloads/Numbers.app") && s.question == nil, "\(s.status)")
        await s.press("cmd+z")
        #expect(s.has("Downloads/Numbers.app/x") && window.asked.prefix(2) == ["move “Numbers.app” to the Trash", "move “Numbers.app” to the Trash"] && window.asked.last?.hasSuffix("/Downloads”") == true, "\(window.asked)")
    }
    @Test func deletingHasItsOwnQuestionFirst() async {
        let (s, window) = await stage()
        s.window.change(.delete_for_good); await s.settle()
        #expect(s.question?.first == "Delete “Numbers.app” permanently?" && window.asked == [])
        await s.press("y")
        #expect(!s.has("Downloads/Numbers.app") && window.asked == ["delete “Numbers.app” permanently"], "\(s.status)")
    }
    /// While the question is open another program puts something else there.
    @Test func whatTheQuestionWasAboutIsWhatGoes() async {
        let (s, window) = await stage()
        s.window.change(.delete_for_good); await s.settle()
        rename(s.home.path + "/Downloads/Numbers.app", s.home.path + "/Downloads/elsewhere"); s.home.file("Downloads/Numbers.app/y", "other")
        await s.press("y")
        #expect(s.has("Downloads/Numbers.app/y") && s.has("Downloads/elsewhere/x") && window.asked == [], "\(s.status)")
    }
    /// A build that was not made by scripts/bundle.sh has no helper, and then nobody is asked.
    @Test func aPlainBuildHasNoHelper() { #expect(PasswordWindow().helper == nil) }
}
