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

@MainActor @Suite struct RenameManyWindowTests {
    private func photos() -> TestFolder {
        let t = TestFolder.ordinary()
        for (i, name) in ["IMG_2041.jpg", "IMG_2042.jpg", "IMG_2043.jpg", "IMG_2050 holiday at the lake with everybody.jpg", "notes.txt"].enumerated() { t.file("Photos/" + name, "\(i)", changed: 1_700_049_600) }
        return t
    }
    private func type(_ s: Stage, _ text: String) async {
        for letter in text { await s.press(letter == " " ? "space" : String(letter)) }
    }

    @Test func replaceWhileTypingAndUndo() async throws {
        let s = await Stage.changing(photos(), at: "Photos")
        await s.press("cmd+a c r")
        let sheet = try #require(s.window.renameSheet)
        #expect(sheet.summary.text == "Nothing changes yet")
        s.picture("rename-empty-dark")
        await type(s, "IMG")
        await s.press("tab")
        await type(s, "Lake")
        #expect(sheet.preview.rows.first?.new == "Lake_2041.jpg" && sheet.summary.text == "4 of 5 will change", "\(sheet.preview)")
        s.picture("rename-replace-dark")
        await s.press("return")
        #expect(s.window.renameSheet == nil && s.has("Photos/Lake_2041.jpg") && s.selected.count == 4 && s.status == "Renamed 4 items", "\(s.rows) \(s.status)")
        await s.press("u")
        #expect(s.has("Photos/IMG_2041.jpg") && !s.has("Photos/Lake_2041.jpg"), "\(s.rows)")
    }
    @Test func aClashIsShownAndNothingCanBeDone() async throws {
        let s = await Stage.changing(photos(), at: "Photos")
        await s.press("cmd+a c r cmd+p")
        let sheet = try #require(s.window.renameSheet)
        await type(s, ".+")
        await s.press("tab")
        await type(s, "same")
        #expect(sheet.summary.isWarning && !sheet.preview.isReady && sheet.preview.rows[0].problem == "another would get the same name", "\(sheet.preview)")
        s.picture("rename-clash-dark")
        await s.press("return")
        #expect(s.window.renameSheet != nil && s.has("Photos/notes.txt"))
        await s.press("escape")
        #expect(s.window.renameSheet == nil && s.has("Photos/notes.txt") && !s.has("Photos/same.jpg"))
    }
    @Test func theOtherWays() async throws {
        let s = await Stage.changing(photos(), at: "Photos", dark: false)
        await s.press("cmd+a c r cmd+3")
        let sheet = try #require(s.window.renameSheet)
        #expect(sheet.preview.rows[0].new == "IMG_2041 1.jpg")
        s.picture("rename-number-light")
        await s.press("cmd+4")
        #expect(sheet.preview.rows[0].new == "img_2041.jpg")
        await s.press("right")
        #expect(sheet.preview.rows[0].new == "IMG_2041.jpg" && sheet.preview.rows[4].new == "NOTES.txt", "\(sheet.preview.rows.map(\.new))")
        s.picture("rename-case-light")
        await s.press("cmd+5 cmd+b")
        #expect(sheet.preview.rows[4].new == "2023-11-15 notes.txt")
        s.picture("rename-date-light")
        await s.press("cmd+2")
        await type(s, "old ")
        await s.press("cmd+e")
        #expect(sheet.preview.rows[4].new == "old notes.txt")
        s.picture("rename-add-light")
        await s.press("return")
        #expect(s.has("Photos/old notes.txt"), "\(s.rows) \(s.status)")
    }
    @Test func inANarrowWindow() async throws {
        let s = await Stage.changing(photos(), at: "Photos", size: NSSize(width: 560, height: 400), dark: false)
        await s.press("cmd+a c r")
        await type(s, "IMG")
        s.picture("rename-narrow-light")
        await s.press("cmd+3")
        s.picture("rename-narrow-number-light")
        #expect(s.window.renameSheet != nil)
    }
    @Test func aThingThatWentMeanwhileStopsAll() async throws {
        let s = await Stage.changing(photos(), at: "Photos")
        await s.press("cmd+a c r cmd+4")
        s.home.remove("Photos/notes.txt")
        await s.press("right return")
        #expect(s.has("Photos/IMG_2041.jpg") && s.status.contains("notes.txt"), "\(s.status)")
    }
}
