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
}
