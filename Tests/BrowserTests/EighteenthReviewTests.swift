import AppKit
import BrowserCore
import FileWorker
import TestFolders
import Testing
@testable import Browser

/// What an independent review found, as the user meets it.
@MainActor @Suite(.serialized) struct EighteenthReviewWindowTests {
    @Test(arguments: ["Documents", "way"]) func oneQuestionAlsoThroughALink(at: String) async {
        let t = TestFolder.ordinary()
        t.file("Documents/box/x", "x"); t.lock("Documents/box/x"); t.link("way", to: "Documents")
        let s = await Stage(t, config: "[general]\nfile_changes = true\n", at: at, vim: false)
        s.pane.shown.select(rows: [s.rows.firstIndex(of: "box")!])
        s.window.change(.delete_for_good); await s.settle()
        #expect(s.question?.contains { $0.contains("contains locked or protected items") } == true, "\(s.question ?? [])")
        await s.press("y")
        #expect(s.question == nil && !s.has("Documents/box"), "\(s.question ?? [])")
    }
    /// Reached by a link, a single locked item is asked about as anywhere else.
    @Test func aLockedItemThroughALink() async {
        let t = TestFolder.ordinary()
        t.file("Documents/plan", "x"); t.lock("Documents/plan"); t.link("way", to: "Documents")
        let s = await Stage(t, config: "[general]\nfile_changes = true\n", at: "way", vim: false)
        s.pane.shown.select(rows: [s.rows.firstIndex(of: "plan")!])
        await s.press("cmd+backspace")
        #expect(s.question?.first == "“plan” is locked. Move it to the Trash anyway?" && s.question?.contains { $0.contains("is locked.") && !$0.contains("anyway") } == false, "\(s.question ?? [])")
        await s.press("escape")
    }
    @Test(arguments: ["protected", "locked", "locked protected"]) func aHeldFolderIsMerged(how: String) async {
        let t = TestFolder.ordinary()
        t.file("Documents/Pictures/a", "a"); t.file("Empty/Pictures/b", "b")
        if how.contains("protected") { t.protect("Documents/Pictures") }
        if how.contains("locked") { t.lock("Documents/Pictures") }
        let start = t.hold("Documents/Pictures"), s = await Stage(t, config: "[general]\nfile_changes = true\n", at: "Documents", vim: false)
        s.window.start(.move([t.path + "/Documents/Pictures"], to: t.path + "/Empty")); await s.settle()
        var asked: [[String]] = []
        while let q = s.question, asked.count < 6 { asked.append(q); await s.press(q[0].contains("already exists") ? "m" : "return"); await s.settle() }
        #expect(asked.count == 2 && s.has("Empty/Pictures/a"), "once about what holds it, once about the name: \(asked)")
        await s.press("cmd+z"); await s.settle()
        #expect(s.has("Documents/Pictures/a") && t.hold("Documents/Pictures") == start, "\(s.status)")
    }
    @Test func screenReadersCanAskForEveryMenu() async throws {
        let s = await Stage(.ordinary(), at: "Downloads", vim: false)
        for view in [s.window.sidebar as ZonedView, s.window.header] {
            let i = try #require(view.zones.firstIndex { $0.menu != nil }), element = try #require(view.accessibilityChildren()?[i] as? NSAccessibilityElement)
            #expect(element.accessibilityPerformShowMenu() && s.app.popUpMenu?.isOpen == true, "\(view.zones[i].name)")
            s.app.popUpMenu?.close()
        }
        let eject = ZoneElement()
        eject.show(Zone(rect: .zero, name: "Eject", action: {}), in: s.window.sidebar)
        #expect(!eject.accessibilityPerformShowMenu(), "it has none")
    }
}
