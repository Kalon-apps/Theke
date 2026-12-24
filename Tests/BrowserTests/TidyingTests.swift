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
