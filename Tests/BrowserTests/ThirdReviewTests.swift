import AppKit
import Testing
import TestFolders
@testable import Browser
@testable import BrowserCore
@testable import FileWorker

/// What the reviewer of the usual keys found.
@Suite(.serialized) @MainActor struct ThirdReviewTests {
    private func home() -> TestFolder {
        let t = TestFolder.ordinary()
        for name in ["banana.txt", "plan.txt", "zebra.txt"] { t.file("Fruit/" + name, name) }
        t.file("Fruit/deep/cherry.txt", "c")
        return t
    }
    private func stage(_ config: String = "") async -> Stage { await Stage.changing(home(), config: config, at: "Fruit", vim: false) }

    // MARK: What was made or renamed is always seen

    @Test func aRenamedFileStaysInView() async {
        let s = await stage()
        await s.press("ban"); await s.press("cmd+r"); await s.press("kiwi"); await s.press("return")
        #expect(s.has("Fruit/kiwi.txt") && s.cursor == "kiwi.txt" && s.rows.count == 4 && s.pane.finding == nil)
    }
    @Test func aRenamedFindIsShownWhereItIs() async {
        let s = await stage()
        await s.press("cmd+shift+f"); await s.press("cherry"); await s.press("down")
        #expect(s.cursor == "cherry.txt")
        await s.press("cmd+r"); await s.press("kiwi"); await s.press("return")
        #expect(s.has("Fruit/deep/kiwi.txt") && s.folder == "/Fruit/deep" && s.cursor == "kiwi.txt")
    }
    @Test func whatIsMadeWhileAFilterIsOnIsMarked() async {
        let s = await stage()
        await s.press("ban"); await s.press("cmd+shift+n"); await s.press("Stuff"); await s.press("return")
        #expect(s.has("Fruit/Stuff") && s.selected == ["Stuff"] && s.pane.finding == nil)
        s.app.outside.copyFiles([s.home.path + "/Documents/plan.txt"])
        await s.press("ban"); await s.press("down cmd+d")
        #expect(s.selected.count == 1 && s.selected[0].hasPrefix("banana") && s.selected[0] != "banana.txt", "it fits the filter, which may stay")
    }

    // MARK: Text and files each get their own keys

    @Test func deletingMeansTheFileThatWasTyped() async {
        let s = await stage()
        await s.press("ban"); await s.press("cmd+backspace")
        #expect(!s.has("Fruit/banana.txt") && s.has("Fruit/plan.txt"))
        #expect(s.pane.finding == nil && s.rows == ["deep", "plan.txt", "zebra.txt"] && s.cursor != nil, "no empty filter is left behind")
        // In a field that was asked for it belongs to the text.
        await s.press("cmd+f"); await s.press("zeb"); await s.press("cmd+backspace")
        #expect(s.has("Fruit/zebra.txt") && s.window.top.typed == "")
    }
    @Test(arguments: ["cmd+backspace", "cmd+up", "cmd+down", "cmd+o"]) func textKeysNeverReachTheMenu(key: String) async {
        for open in ["cmd+r", "cmd+shift+n", "cmd+shift+p"] {
            let s = await stage()
            await s.press("down"); await s.press(open); await s.press("abc")
            let event = Press.event(KeyChord(key)!, in: s.window.window)!
            #expect(s.window.window.performKeyEquivalent(with: event), "\(open) \(key)")
            #expect(s.folder == "/Fruit" && s.has("Fruit/banana.txt") && s.outside.notes.isEmpty, "\(open) \(key)")
        }
    }
    @Test func deletingToTheStartWorksInThePalette() async {
        let s = await stage()
        await s.press("cmd+shift+p"); await s.press("size"); await s.press("cmd+backspace")
        #expect((s.window.palette?.shown.count ?? 0) > 10)
    }
    @Test func undoHasOneLineAndTheTextComesFirst() async {
        let s = await stage()
        let edit = s.app.makeMainMenu().items.first { $0.title == "Edit" }!.submenu!
        for (key, flags) in [("z", NSEvent.ModifierFlags.command), ("z", [.command, .shift])] {
            #expect(edit.items.filter { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == flags }.count == 1)
        }
        await s.press("ban"); await s.press("cmd+backspace")
        #expect(!s.has("Fruit/banana.txt"))
        await s.press("down cmd+r"); await s.press("x")
        s.window.window.undo(nil); await s.settle()
        #expect(!s.has("Fruit/banana.txt") && s.window.renaming != nil, "the undo was for the text")
        await s.press("escape")
        s.window.window.undo(nil); await s.settle()
        #expect(s.has("Fruit/banana.txt"))
    }
    @Test func anotherCommandKeepsTheNewName() async {
        let s = await stage()
        await s.press("ban"); await s.press("cmd+r"); await s.press("kiwi"); await s.press("cmd+t")
        #expect(s.has("Fruit/kiwi.txt") && s.window.panes.count == 2)
    }

    // MARK: Finding commands

    @Test(arguments: [("delet", Command.trash), ("remove", .trash), ("bin", .trash), ("find", .filter), ("preferences", .open_settings), ("info", .toggle_preview), ("full", .full_screen), ("directory", .new_folder), ("reload", .refresh), ("shortcuts", .show_keys)])
    func otherWordsFindIt(word: String, command: Command) async {
        let s = await stage()
        await s.press("cmd+shift+p"); await s.press(word)
        #expect(s.window.palette?.shown.first == command, "\(word): \(s.window.palette!.shown.prefix(3))")
    }
    @Test func theListIsShortUntilOneTypes() async {
        let s = await stage()
        await s.press("cmd+shift+p")
        let shown = s.window.palette!.shown
        #expect(!shown.contains(.tab_1) && !shown.contains(.down) && !shown.contains(.select_up))
        #expect(shown.firstIndex(of: .rename)! < 12, "what one does with files comes first")
        await s.press("ta b")
        #expect(s.window.palette!.shown.first != .tab_1 && s.window.palette!.shown.contains(.tab_1))
    }
    @Test func theMenuShowsTheKeyOfTheTrash() async {
        let s = await stage()
        let file = s.app.makeMainMenu().items.first { $0.title == "File" }!.submenu!
        #expect(file.items.first { $0.title == "Move to the Trash" }!.keyEquivalent == "\u{8}")
    }
    @Test func thePageOfKeysShowsWhatIsSwitchedOff() async {
        let s = await Stage(home(), at: "Fruit", vim: false)
        let group = KeysView.groups(s.app.keyMap, false).first { $0.title.hasPrefix("Changing files") }!
        #expect(group.title.contains("switched off") && group.rows.contains { $0.title == "Rename" && $0.isOff } && group.rows.contains { $0.title == "Copy" && !$0.isOff })
        await s.press("cmd+/"); s.picture("keys-off")
    }

    // MARK: Small things

    @Test func onePageAtATime() async {
        let s = await stage()
        await s.press("cmd+shift+p"); s.window.run(.about)
        #expect(s.window.palette == nil && s.window.about != nil)
        s.window.run(.show_keys)
        #expect(s.window.about == nil && s.window.keysView != nil)
        s.window.run(.command_palette)
        #expect(s.window.keysView == nil && s.window.palette != nil)
        s.window.apply(s.app.settings)
        #expect(s.window.palette == nil)
    }
    @Test func returnWaitsForTheFirstFind() async {
        let s = await stage("typing = \"search\"\n")
        for key in ["cherry", "return"] { Press.send(key, to: s.window) }
        #expect(s.window.top.editing == .find && s.outside.notes.isEmpty, "nothing is found yet, so the field stays")
        await s.settle()
        await s.press("return")
        #expect(s.outside.notes == ["open \(s.home.path)/Fruit/deep/cherry.txt"])
    }
    @Test func aMessageThatDoesNotFitIsAskedToBeRead() async {
        let s = await Stage(home(), at: "Fruit", size: NSSize(width: 460, height: 320), vim: false)
        await s.press("ban"); await s.press("cmd+r")
        #expect(s.question?.joined().contains("file_changes = true") == true)
        s.picture("off-small")
    }

    // MARK: Changing files

    private func hold(_ key: String, _ s: Stage) async {
        for _ in 1...5 { _ = s.window.handle(Press.event(KeyChord(key)!, in: s.window.window, isHeld: true)!); await s.settle() }
    }
    @Test func aHeldKeyDoesNotGoThroughAllFiles() async {
        let s = await stage()
        await s.press("cmd+backspace")
        let left = s.rows
        await hold("cmd+backspace", s); await hold("cmd+d", s)
        #expect(s.rows == left && left.count == 3)
        await s.press("cmd+z"); await hold("cmd+z", s)
        #expect(s.rows.count == 4)
        await s.press("home"); await hold("down", s)
        #expect(s.cursor == s.rows.last, "going through the list by holding a key is as it was")
        await s.press("cmd+d")
        #expect(s.rows.count == 5)
    }
    @Test func theTrashKeyInTheSidebarIsAnswered() async {
        let s = await stage()
        await s.press("tab cmd+backspace")
        #expect(s.rows.count == 4 && s.status == "The keys are in the sidebar. ⇥ goes back to the files", "\(s.status)")
    }
    @Test func aQuestionLetsTheMacSleep() async {
        let s = await stage()
        s.home.file("Documents/banana.txt", "another")
        s.app.outside.copyFiles([s.home.path + "/Documents/banana.txt"])
        await s.press("cmd+v")
        #expect(s.question != nil && !s.app.changes.keepsAwake)
        await s.press("b")
        #expect(s.question == nil && !s.app.changes.keepsAwake && s.rows.count == 5)
    }
    @Test func afterACrashItSaysWhatIsTrue() async {
        let s = await stage()
        s.app.changes.tell([.init(title: "Copy 3 items to “Empty”", isNothing: true)])
        #expect(s.status == "Interrupted: Copy 3 items to “Empty”. Nothing was done")
        s.app.changes.tell([.init(title: "Copy 3 items to “Empty”", damaged: ["one.jpg"], areInTrash: false)])
        #expect(s.question?.last?.contains("The copy is deleted again; the original is where it was") == true, "\(s.question ?? [])")
        await s.press("escape")
        s.app.changes.tell([.init(title: "Move “a” to “Stick”", waiting: "/x/.theke-1/a")])
        #expect(s.question?.last?.contains("the original waits in the hidden folder “/x/.theke-1”") == true, "\(s.question ?? [])")
        s.picture("waiting original")
    }
    @Test func whatWaitsForALongCopySaysSo() async {
        let s = await stage(), gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var isFirst = true
        s.app.changes.worker.hand.beforeChange = { _ in if isFirst { isFirst = false; _ = gate.wait(timeout: .now() + 20) } }
        s.window.start(.copy([s.home.path + "/Downloads/one.jpg"], to: s.home.path + "/Empty"))
        try? await Task.sleep(for: .milliseconds(500))
        s.window.start(.rename(s.home.path + "/Fruit/plan.txt", to: "new plan.txt"))
        #expect(s.status.hasPrefix("Then: Rename “plan.txt” to “new plan.txt”  ·  Now: Copy “one.jpg” to “Empty”"), "\(s.status)")
        s.picture("waiting change")
        gate.signal(); await s.settle()
        #expect(s.has("Fruit/new plan.txt") && s.has("Empty/one.jpg"))
    }
    @Test func pastingTwiceAfterACutMovesOnce() async {
        let s = await stage()
        await s.press("end cmd+x"); s.window.go(s.home.path + "/Empty"); await s.settle()
        Press.send("cmd+v", to: s.window); Press.send("cmd+v", to: s.window)
        await s.settle()
        #expect(s.rows == ["zebra.txt"] && s.question == nil && !s.status.contains("Not done"), "\(s.status)")
    }
    @Test func onlyAPartIsLeftIsSaid() async {
        let s = await stage()
        s.app.changes.tell([.init(title: "Move “dir” to “Stick”", rests: [.init(path: "/x/in/dir", copy: "/Volumes/Stick/My project")])])
        #expect(s.question?.last == "“dir” was being taken away from “in”, so what is there now is not whole. The whole one is the copy: “/Volumes/Stick/My project”. Keep that one.", "\(s.question ?? [])")
        await s.press("escape")
        s.app.changes.tell([.init(title: "Copy “one” to “Stick”", doubtful: ["one"])])
        #expect(s.question?.last?.contains("nothing was done with it") == true)
        s.picture("doubtful")
    }
}
