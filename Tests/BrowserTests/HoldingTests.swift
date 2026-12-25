import BrowserCore
import FileWorker
import Foundation
import TestFolders
import Testing
@testable import Browser

/// Folders that macOS protects: one question, then the Trash; undo and Put Back bring them back as they were.
@MainActor @Suite struct HoldingTests {
    private func stage(ask: Bool = false, dark: Bool = true) async -> Stage {
        let t = TestFolder.ordinary()
        t.file("Music/song.txt", "song"); t.file("Movies/film.txt", "film")
        t.protect("Music"); t.protect("Documents")
        return await Stage(t, config: "[general]\nfile_changes = true\nask_before_trash = \(ask)\n", dark: dark, vim: false)
    }
    private func select(_ s: Stage, _ names: String...) { s.pane.shown.select(rows: names.compactMap { s.rows.firstIndex(of: $0) }) }

    @Test(arguments: [false, true]) func oneQuestionForAProtectedFolder(asks: Bool) async {
        let s = await stage(ask: asks), start = s.home.hold("Music")
        select(s, "Music")
        await s.press("cmd+backspace")
        #expect(s.question == ["Move “Music” to the Trash?", "macOS protects this folder. Apps that use it may create it again."])
        s.picture("holding-one")
        await s.press("escape")
        #expect(s.question == nil && s.has("Music/song.txt") && s.home.hold("Music") == start)
        await s.press("cmd+backspace return")
        #expect(s.question == nil && !s.has("Music") && s.has(".Trash/Music/song.txt"), "\(s.question ?? []) \(s.status)")
        await s.press("cmd+z")
        #expect(s.has("Music/song.txt") && s.home.hold("Music") == start, "\(s.status)")
        await s.press("cmd+shift+z")
        s.window.go(s.home.path + "/.Trash"); await s.settle()
        select(s, "Music")
        s.window.run(.put_back); await s.settle()
        #expect(s.has("Music/song.txt") && s.home.hold("Music") == start, "\(s.question ?? []) \(s.status)")
    }
    @Test func oneQuestionForSeveral() async {
        let s = await stage()
        select(s, "Movies", "Music", "Documents")
        await s.press("cmd+backspace")
        #expect(s.question == ["Move 3 items to the Trash?", "macOS protects “Documents” and “Music”. Apps that use them may create them again."])
        s.picture("holding-several")
        await s.press("return")
        #expect(!s.has("Movies") && !s.has("Music") && !s.has("Documents") && s.question == nil, "\(s.status)")
    }
    @Test func whatNothingHoldsGoesWithoutAQuestion() async {
        let s = await stage()
        select(s, "Movies")
        await s.press("cmd+backspace")
        #expect(s.question == nil && !s.has("Movies"))
    }
    @Test func whatMacOSNeedsStaysAndASentenceSaysSo() async {
        let s = await stage()
        s.home.folder("Library/Things"); s.pane.refresh(); await s.settle()
        select(s, "Library")
        await s.press("cmd+backspace")
        #expect(s.status == "“Library” can't be moved to the Trash because macOS needs it" && s.question == nil && s.has("Library/Things"))
    }

    // MARK: Locked items and read-only folders

    private func locked() async -> Stage {
        let t = TestFolder.ordinary()
        t.lock("Documents/plan.txt"); t.file("Documents/box/x", "x"); t.lock("Documents/box/x"); t.file("Shut/a.txt", "a"); t.mode("Shut", 0o555)
        return await Stage(t, config: "[general]\nfile_changes = true\n", at: "Documents", vim: false)
    }
    @Test func aLockedItemIsAskedAboutAsInFinder() async {
        let s = await locked()
        select(s, "plan.txt")
        await s.press("cmd+backspace")
        #expect(s.question == ["“plan.txt” is locked. Move it to the Trash anyway?"], "\(s.question ?? []) \(s.status)")
        s.picture("holding-locked")
        await s.press("return")
        #expect(s.has(".Trash/plan.txt") && !s.has("Documents/plan.txt"), "\(s.status)")
        await s.press("cmd+z")
        #expect(s.home.hold("Documents/plan.txt") == "locked 644", "\(s.status)")
    }
    @Test func movingAndRenamingAsk() async {
        let s = await locked(), path = s.home.path + "/Documents/plan.txt"
        s.window.start(.rename(path, to: "new.txt")); await s.settle()
        #expect(s.question == ["“plan.txt” is locked. Rename it anyway?"])
        await s.press("return")
        #expect(s.home.hold("Documents/new.txt") == "locked 644", "\(s.status)")
        s.window.start(.move([s.home.path + "/Shut/a.txt", s.home.path + "/Documents/new.txt"], to: s.home.path + "/Empty")); await s.settle()
        #expect(s.question == ["Move 2 items?", "“new.txt” is locked.", "The folder “Shut” is read-only."])
        await s.press("return")
        #expect(s.has("Empty/a.txt") && s.home.hold("Empty/new.txt") == "locked 644" && s.home.hold("Shut") == "555", "\(s.status)")
    }
    @Test func deletingAsksOnceForAll() async {
        let s = await locked()
        select(s, "box", "plan.txt")
        s.window.change(.delete_for_good); await s.settle()
        #expect(s.question == ["Delete 2 items permanently?", "Including the contents, 3 items will be deleted.", "“plan.txt” is locked.", "“box” contains locked or protected items.", "This can't be undone."], "\(s.question ?? [])")
        s.picture("holding-delete")
        await s.press("y")
        #expect(s.question == nil && !s.has("Documents/box") && !s.has("Documents/plan.txt"), "\(s.question ?? []) \(s.status)")
    }
    @Test func whatIsFoundOnTheWayIsAskedThen() async {
        let s = await locked()
        s.window.start(.deleteForGood([s.home.path + "/Documents/box"])); await s.settle()
        #expect(s.question == ["Delete “box” permanently?", "“box” contains locked or protected items.", "This can't be undone."], "\(s.question ?? [])")
        await s.press("escape")
        #expect(s.has("Documents/box/x") && s.question == nil)
    }
    @Test func emptyingTheTrashSaysWhatIsLocked() async {
        let s = await locked()
        s.home.file(".Trash/old", "o"); s.home.lock(".Trash/old"); s.home.file(".Trash/other", "o")
        s.window.run(.empty_trash); await s.settle()
        #expect(s.question?.contains("“old” is locked.") == true, "\(s.question ?? [])")
        await s.press("y")
        #expect(!s.has(".Trash/old") && !s.has(".Trash/other") && s.question == nil, "\(s.status)")
    }
}
