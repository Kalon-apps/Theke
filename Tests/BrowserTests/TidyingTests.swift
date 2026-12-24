import AppKit
import BrowserCore
@testable import FileWorker
import TestFolders
import Testing
@testable import Browser

/// Many names, folders around files, aliases, links and the Trash, as the user sees and presses them.
@MainActor @Suite struct TidyingWindowTests {
    @Test func newFolderWithTheSelection() async {
        let s = await Stage.changing(at: "Downloads")
        await s.press("j shift+down c a")
        #expect(s.question?.first == "New folder with 2 items", "\(s.question ?? [])")
        await s.press("return")
        #expect(s.window.question?.complaint == "It needs a name")
        await s.press("one.jpg return")
        #expect(s.window.question?.complaint == "There is already “one.jpg” here")
        s.window.question?.subviews.compactMap { $0 as? NSTextField }.first?.stringValue = ""
        await s.press("Pictures return")
        #expect(s.rows == ["Pictures", "one.jpg"] && s.selected == ["Pictures"] && s.has("Downloads/Pictures/two.zip"), "\(s.rows)")
        #expect(s.status == "Moved 2 items to the new folder “Pictures”", "\(s.status)")
        await s.press("u")
        #expect(s.rows == ["one.jpg", "three.jpg", "two.zip"] && !s.has("Downloads/Pictures"), "\(s.rows)")
    }
}

@MainActor @Suite struct AliasWindowTests {
    @Test func makeAnAliasAndALink() async {
        let s = await Stage.changing(at: "Documents")
        await s.press("G c l")
        #expect(s.selected == ["plan.txt alias"] && s.status == "Made an alias of “plan.txt”", "\(s.rows) \(s.status)")
        await s.press("G k c L")
        #expect(s.has("Documents/plan.txt link"), "\(s.rows) \(s.status)")
    }
    @Test func openingAnAliasLeadsOn() async {
        let s = await Stage.changing(at: "Documents")
        await s.press("g g c l")
        s.window.go(s.home.path + "/Documents", item: "Notes alias"); await s.settle()
        await s.press("return")
        #expect(s.folder == "/Documents/Notes", "\(s.folder)")
        s.window.go(s.home.path + "/Documents", item: "plan.txt"); await s.settle()
        await s.press("c l")
        await s.press("return")
        #expect(s.outside.notes.last == "open \(s.home.path)/Documents/plan.txt", "\(s.outside.notes)")
        s.home.remove("Documents/plan.txt")
        s.pane.refresh(); await s.settle()
        await s.press("return return")
        #expect(s.status == "There is nothing where “plan.txt alias” leads", "\(s.status)")
    }
}
