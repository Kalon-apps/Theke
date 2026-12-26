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
        #expect(s.window.question?.complaint == "Enter a name")
        await s.press("one.jpg return")
        #expect(s.window.question?.complaint == "An item named “one.jpg” already exists")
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
        #expect(s.status == "The original of “plan.txt alias” can't be found", "\(s.status)")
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
        #expect(sheet.summary.text == "No changes yet")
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
    /// macOS turns dark, or the colours change, while something is being typed.
    @Test(arguments: ["cmd+a c r", "cmd+shift+p", "cmd+i"]) func newColoursLeaveOpenSheetsAsTheyAre(keys: String) async throws {
        let s = await Stage.changing(photos(), at: "Photos")
        await s.press(keys)
        let sheet = try #require((s.window.renameSheet ?? s.window.palette ?? s.window.info) as ZonedView?)
        if sheet !== s.window.info { await type(s, "IMG") }
        let keyboard = s.window.window.firstResponder
        s.home.file(".config/\(Product.command)/colors.toml", "[dark]\ntext = \"#123456\"\n")
        s.app.filesChanged()
        await s.settle()
        #expect(sheet.superview != nil && (s.window.renameSheet ?? s.window.palette ?? s.window.info) as ZonedView? === sheet)
        #expect(sheet.look.palette == s.app.look.palette && s.window.window.firstResponder === keyboard)
        for field in sheet.subviews.compactMap({ $0 as? NSTextField }) { #expect(field.textColor == s.app.look.palette[.text].nsColor) }
    }
    @Test func aClashIsShownAndNothingCanBeDone() async throws {
        let s = await Stage.changing(photos(), at: "Photos")
        await s.press("cmd+a c r cmd+p")
        let sheet = try #require(s.window.renameSheet)
        await type(s, ".+")
        await s.press("tab")
        await type(s, "same")
        #expect(sheet.summary.isWarning && !sheet.preview.isReady && sheet.preview.rows[0].problem == "another item would get the same name", "\(sheet.preview)")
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

@MainActor @Suite struct TrashWindowTests {
    /// The keys of Vim: "d d" throws away, "g x" goes to the Trash, "d p" puts back, "d E" empties.
    private func thrown(_ keys: String = "d d", dark: Bool = true, size: NSSize = NSSize(width: 1000, height: 640)) async -> Stage {
        let s = await Stage.changing(at: "Downloads", size: size, dark: dark)
        await s.press(keys)
        await s.press("g x")
        return s
    }
    private func finderOnly(_ s: Stage, _ name: String) async {
        s.home.file(".Trash/" + name, "x")
        s.window.run(.refresh); await s.settle(); await s.settle()
    }

    @Test func theTrashIsSeenAlsoWhenThereIsNoneYet() async {
        let s = await Stage.changing(at: "Downloads")
        try? FileManager.default.removeItem(atPath: s.home.path + "/.Trash")
        await s.press("g x")
        #expect(s.folder == "/.Trash" && s.window.message.content?.title == "The Trash is empty" && s.window.message.content?.button == nil, "\(s.folder) \(String(describing: s.window.message.content))")
        s.home.file(".Trash/.DS_Store", "notes")
        s.window.run(.refresh); await s.settle(); await s.settle()
        #expect(s.window.message.content?.title == "The Trash is empty" && s.window.message.content?.button == nil, "\(String(describing: s.window.message.content))")
        #expect(s.pane.title == "Trash" && Paths.crumbs(s.pane.folder, home: s.home.path).map(\.title) == ["Home", "Trash"])
        s.picture("trash-empty-dark")
        await s.press("d E")
        #expect(s.question == nil && s.status == "The Trash is empty", "\(s.status)")
    }
    @Test func putBack() async {
        let s = await thrown("shift+down d d")
        #expect(s.rows == ["one.jpg", "three.jpg"] && !s.has("Downloads/one.jpg"), "\(s.rows)")
        await s.press("shift+down d p")
        #expect(s.has("Downloads/one.jpg") && s.has("Downloads/three.jpg") && s.rows == [], "\(s.rows) \(s.status)")
        #expect(s.status == "Put 2 items back", "\(s.status)")
        await s.press("u")
        #expect(s.has(".Trash/one.jpg") && !s.has("Downloads/one.jpg"), "\(s.status)")
    }
    @Test func onlyOutOfTheTrash() async {
        let s = await Stage.changing(at: "Downloads")
        await s.press("d p")
        #expect(s.status == "Only items at the top level of the Trash can be put back" && s.has("Downloads/one.jpg"), "\(s.status)")
    }
    @Test func theFolderItWasInIsGone() async {
        let s = await Stage.changing(at: "Documents/Notes")
        await s.press("d d")
        try? FileManager.default.removeItem(atPath: s.home.path + "/Documents/Notes")
        await s.press("g x d p")
        #expect(s.question == ["The folder “Notes” no longer exists", "“a.md” was in it."], "\(s.question ?? [])")
        s.picture("trash-folder-gone-dark")
        await s.press("escape")
        #expect(s.has(".Trash/a.md") && !s.has("Documents/Notes"))
        await s.press("d p return")
        #expect(s.has("Documents/Notes/a.md") && !s.has(".Trash/a.md"), "\(s.status)")
    }
    /// The window leaves a folder that is gone by itself, but not when the user is on the way to another one.
    @Test func leavingAFolderThatIsGoneTakesNobodyElsewhere() async {
        for _ in 0..<5 {
            let s = await Stage.changing(at: "Documents/Notes")
            try? FileManager.default.removeItem(atPath: s.home.path + "/Documents/Notes")
            s.pane.refresh()
            while !s.status.contains("no longer there") { await Task.yield() }
            s.window.go(s.home.path + "/Downloads")
            await s.settle(); try? await Task.sleep(for: .milliseconds(50)); await s.settle()
            #expect(s.folder == "/Downloads")
        }
    }
    @Test func orItIsTakenSomewhereElse() async {
        let s = await Stage.changing(at: "Documents/Notes")
        await s.press("d d")
        try? FileManager.default.removeItem(atPath: s.home.path + "/Documents/Notes")
        await s.press("g x d p m")
        #expect(s.status == "Open the destination folder and paste" && s.outside.pastedFiles() == [s.home.path + "/.Trash/a.md"], "\(s.status)")
        await s.press("g d cmd+v")
        #expect(s.has("Downloads/a.md") && !s.has(".Trash/a.md"), "\(s.folder) \(s.status)")
    }
    @Test func onlyTheFinderKnows() async {
        let s = await thrown()
        await finderOnly(s, "from elsewhere.txt")
        await s.press("shift+up")
        #expect(s.selected.count == 2, "\(s.selected) \(s.rows)")
        await s.press("d p")
        #expect(s.has("Downloads/one.jpg") && s.has(".Trash/from elsewhere.txt"))
        #expect(s.status == "Put “one.jpg” back. Only Finder knows the original location of “from elsewhere.txt”", "\(s.status)")
        await s.press("d p")
        #expect(s.question == ["The original location is unknown", "Only Finder knows the original location of “from elsewhere.txt”. Choose “Put Back” in Finder, or cut it here and paste it where you want it."], "\(s.question ?? [])")
        s.picture("trash-unknown-dark")
    }
    @Test func emptyingAsksFirst() async {
        for dark in [true, false] {
            let s = await thrown("shift+down d d", dark: dark)
            await s.press("d E")
            #expect(s.question == ["Empty Trash?", "2 items, 4 bytes", "This can't be undone."], "\(s.question ?? [])")
            s.picture("trash-ask-\(dark ? "dark" : "light")")
            // Return is the harmless answer.
            await s.press("return")
            #expect(s.question == nil && s.has(".Trash/one.jpg"))
            await s.press("d E")
            s.home.file(".Trash/came later", "l")
            await s.press("y")
            #expect(!s.has(".Trash/one.jpg") && !s.has(".Trash/three.jpg") && s.has(".Trash/came later"), "\(s.status)")
            #expect(s.status == "Emptied Trash", "\(s.status)")
        }
    }
    @Test func emptyingFromElsewhereSaysWhatStays() async {
        let s = await Stage.changing(at: "Downloads", size: NSSize(width: 560, height: 420), dark: false)
        await s.press("shift+down d d")
        chflags(s.home.path + "/.Trash/one.jpg", UInt32(UF_APPEND))
        defer { chflags(s.home.path + "/.Trash/one.jpg", 0) }
        await s.press("d E")
        s.picture("trash-ask-narrow-light")
        await s.press("y")
        #expect(s.has(".Trash/one.jpg") && !s.has(".Trash/three.jpg"), "\(s.question ?? []) \(s.status)")
        #expect((s.status + (s.question ?? []).joined()).contains("one.jpg"), "\(s.question ?? []) \(s.status)")
    }
    @Test func theTrashOfAnotherDiskBelongsToIt() async {
        let s = await thrown()
        let disk = s.home.path + "/Stick"
        s.home.file("Stick/.Trashes/\(getuid())/old.txt", "old")
        s.app.show([Disk(name: "Stick", path: disk, free: 1, total: 2, canEject: true)])
        await s.press("d E")
        #expect(s.question?.dropFirst().first == "2 items, 4 bytes, on 2 disks", "\(s.question ?? [])")
        await s.press("y")
        #expect(!s.has("Stick/.Trashes/\(getuid())/old.txt") && !s.has(".Trash/one.jpg"), "\(s.status)")
    }
    @Test func inTheTrashThrowingAwayIsForGood() async {
        let s = await thrown()
        await s.press("d d")
        #expect(s.question?.first == "Delete “one.jpg” permanently?", "\(s.question ?? []) \(s.status)")
        // Pressed once too often, or held a little too long, it deletes nothing.
        await s.press("d d")
        Press.event(KeyChord("y")!, in: s.window.window, isHeld: true).map(s.window.window.sendEvent); await s.settle()
        #expect(s.question != nil && s.has(".Trash/one.jpg"))
        await s.press("y")
        #expect(!s.has(".Trash/one.jpg"), "\(s.status)")
    }
    @Test func pictures() async {
        for dark in [true, false] {
            let s = await thrown("shift+down d d", dark: dark)
            s.picture("trash-\(dark ? "dark" : "light")")
        }
    }
}
