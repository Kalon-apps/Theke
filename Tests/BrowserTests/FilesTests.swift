import AppKit
import BrowserCore
@testable import FileWorker
import TestFolders
import Testing
@testable import Browser

/// Changing files from the window. What the worker does is tested on its own; here it is what the user sees and presses.
@MainActor @Suite struct FilesTests {
    @Test func withTheSwitchOffNothingCanBeChanged() async {
        let s = await Stage(.ordinary(), at: "Documents")
        for keys in ["d d", "cmd+backspace", "x", "p", "a", "r", "c c", "d D", "u"] {
            await s.press(keys)
            #expect(s.status.contains(Settings.whyOff), "\(keys): \(s.status)")
            #expect(s.window.question == nil && s.window.renaming == nil)
        }
        #expect(s.rows == ["Notes", "plan.txt"])
        #expect(s.window.dragsMove == false && s.window.drop([s.home.path + "/Downloads/one.jpg"], on: s.pane.folder, [.copy, .move]) == [])
        #expect(!KeysView.groups(s.app.keyMap, false).contains { $0.title.hasPrefix(Command.Group.changing.rawValue) && $0.rows.contains { !$0.isOff && $0.title != "Copy" } })
    }
    @Test func copyAndPaste() async {
        let s = await Stage.changing(at: "Documents")
        await s.press("G y g h")
        s.window.go(s.home.path + "/Empty"); await s.settle()
        await s.press("p")
        #expect(s.rows == ["plan.txt"] && s.selected == ["plan.txt"] && s.has("Documents/plan.txt"))
        #expect(s.status == "Copied “plan.txt” to “Empty”", "\(s.status)")
        await s.press("u")
        #expect(s.rows.isEmpty && s.status.hasPrefix("Undone"), "\(s.status)")
        await s.press("U")
        #expect(s.rows == ["plan.txt"] && s.status.hasPrefix("Redone"), "\(s.status)")
    }
    @Test func cutAndPasteMovesOnce() async {
        let s = await Stage.changing(at: "Documents")
        await s.press("G cmd+x")
        #expect(s.window.isCut(s.window.list, 1) && !s.window.isCut(s.window.list, 0))
        s.window.go(s.home.path + "/Empty"); await s.settle()
        await s.press("cmd+v")
        #expect(s.rows == ["plan.txt"] && !s.has("Documents/plan.txt"))
        #expect(s.app.changes.cut == nil)
    }
    /// Something else came onto the clipboard after cutting: that is copied, not moved.
    @Test func aLaterCopyIsNoCut() async {
        let s = await Stage.changing(at: "Documents")
        await s.press("G x")
        s.outside.copyFiles([s.home.path + "/Downloads/one.jpg"])
        s.window.go(s.home.path + "/Empty"); await s.settle()
        await s.press("p")
        #expect(s.rows == ["one.jpg"] && s.has("Downloads/one.jpg") && s.has("Documents/plan.txt"))
    }
    @Test func trashAndUndo() async {
        let s = await Stage.changing(at: "Downloads")
        await s.press("j shift+down d d")
        #expect(s.rows == ["one.jpg"] && s.has(".Trash/three.jpg") && s.has(".Trash/two.zip"), "\(s.rows)")
        #expect(s.cursor == "one.jpg")
        await s.press("cmd+z")
        #expect(s.rows.count == 3 && s.selected.count == 2)
    }
    @Test func deletingForGoodAsksFirst() async {
        let s = await Stage.changing(at: "Downloads")
        await s.press("d D")
        #expect(s.question?.first == "Delete “one.jpg” permanently?")
        await s.press("return")
        #expect(s.question == nil && s.has("Downloads/one.jpg"))
        await s.press("d D escape")
        #expect(s.question == nil && s.has("Downloads/one.jpg"))
        await s.press("d D y")
        #expect(s.question == nil && !s.has("Downloads/one.jpg") && !s.has(".Trash/one.jpg"))
    }
    @Test func newFolderIsSelected() async {
        let s = await Stage.changing(at: "Documents")
        await s.press("a return")
        #expect(s.window.question?.complaint == "Enter a name")
        await s.press("N e w return")
        #expect(s.question == nil && s.selected == ["New"] && s.has("Documents/New"), "\(s.rows)")
        await s.press("A plan.txt return")
        #expect(s.window.question?.complaint == "An item named “plan.txt” already exists")
        await s.press("escape")
        #expect(s.question == nil && s.rows == ["New", "Notes", "plan.txt"])
    }
    @Test func renameInTheRow() async throws {
        let s = await Stage.changing(at: "Documents")
        await s.press("G r")
        let field = try #require(s.window.renaming?.field)
        #expect(field.text.stringValue == "plan.txt" && field.text.currentEditor()?.selectedRange == NSRange(location: 0, length: 4))
        #expect(s.window.list.rect(1).contains(field.frame.insetBy(dx: 0, dy: 1)))
        await s.press("idea return")
        #expect(s.rows == ["Notes", "idea.txt"] && s.selected == ["idea.txt"] && s.window.renaming == nil, "\(s.rows)")
        await s.press("r x escape")
        #expect(s.rows == ["Notes", "idea.txt"] && s.window.renaming == nil)
        await s.press("f2 Notes")
        s.window.renaming?.field.text.currentEditor()?.selectAll(nil)
        await s.press("Notes return")
        #expect(s.rows == ["Notes", "idea.txt"] && s.window.renaming != nil && s.status.contains("An item named “Notes” already exists"), "\(s.status)")
        await s.press("escape")
        await s.press("r a/b return")
        #expect(s.rows == ["Notes", "idea.txt"] && s.status.contains("“/”") && s.window.renaming != nil, "\(s.status)")
    }
    /// The folder changes on disk while a name is being typed.
    @Test func renameFollowsItsRow() async throws {
        let s = await Stage.changing(at: "Documents")
        await s.press("G r")
        let before = try #require(s.window.renaming?.field.frame)
        s.home.file("Documents/Notes2", "x")
        s.pane.refresh(); await s.settle()
        #expect(s.rows.count == 3 && s.window.renaming != nil)
        #expect(try #require(s.window.renaming?.field.frame.minY) > before.minY)
    }
    @Test func duplicateMakesACopyBesideIt() async {
        let s = await Stage.changing(at: "Documents")
        await s.press("G c c")
        #expect(s.rows == ["Notes", "plan copy.txt", "plan.txt"] && s.selected == ["plan copy.txt"], "\(s.rows)")
    }

    // MARK: Questions

    private func clash() async -> Stage {
        let t = TestFolder.ordinary()
        t.file("Empty/one.jpg", "mine", changed: 50)
        t.file("Empty/two.zip", "mine", changed: 50)
        let s = await Stage.changing(t, at: "Downloads")
        await s.press("cmd+a y")
        s.window.go(t.path + "/Empty"); await s.settle()
        return s
    }
    @Test func aTakenNameIsAskedAbout() async {
        let s = await clash()
        await s.press("p")
        #expect(s.question?.first == "“one.jpg” already exists in “Empty”" && s.question?[1].hasSuffix("(newer)") == true, "\(s.question ?? [])")
        await s.press("r")
        #expect(s.question?.first == "“two.zip” already exists in “Empty”")
        await s.press("b")
        #expect(s.question == nil && s.rows == ["one.jpg", "three.jpg", "two 2.zip", "two.zip"], "\(s.rows)")
        #expect(s.home.text("Empty/one.jpg") == "1" && s.home.text(".Trash/one.jpg") == "mine")
    }
    @Test func oneAnswerForAll() async {
        let s = await clash()
        await s.press("p a s")
        #expect(s.question == nil && s.rows == ["one.jpg", "three.jpg", "two.zip"] && s.home.text("Empty/one.jpg") == "mine")
        #expect(s.status.contains("2 skipped"), "\(s.status)")
    }
    @Test func escapeStopsAndLeavesAllAsItWas() async {
        let s = await clash()
        await s.press("p escape")
        #expect(s.question == nil && s.rows == ["one.jpg", "two.zip"] && s.app.changes.isBusy == false && s.status.hasPrefix("Stopped"), "\(s.status)")
    }
    /// The worker must not wait for ever for a window that is gone.
    @Test func closingTheWindowAnswersTheQuestion() async {
        let s = await clash()
        await s.press("p")
        let window = s.window!
        await s.press("cmd+shift+w")
        #expect(!window.isClosed && s.app.changes.isBusy)
        await s.press("cmd+shift+w")
        #expect(await s.until { !s.app.changes.isBusy })
        #expect(window.isClosed && s.home.text("Empty/one.jpg") == "mine" && !s.has("Empty/three.jpg"))
    }
    @Test func severalProblemsAreListed() async {
        let s = await Stage.changing(at: "Downloads")
        await s.press("cmd+a y")
        s.home.remove("Downloads/one.jpg"); s.home.remove("Downloads/two.zip")
        s.window.go(s.home.path + "/Empty"); await s.settle()
        await s.press("p")
        #expect(s.question?.first == "Copy 3 items to “Empty”: 2 failed" && s.question?.last == "The other one is done.", "\(s.question ?? [])")
        await s.press("return")
        #expect(s.question == nil && s.rows == ["three.jpg"])
    }
    @Test func progressAndStop() async {
        let s = await Stage.changing(at: "Documents")
        let view = s.window.status
        view.content = .init(left: "Copy “big”", right: "", progress: 0.4)
        #expect(view.zones.map(\.name) == ["Stop"])
    }

    // MARK: Dragging

    @Test func whereADropGoes() async {
        let s = await Stage.changing(), w = s.window!, home = s.home.path
        let file = home + "/Documents/plan.txt", all: NSDragOperation = [.copy, .move, .generic, .link]
        #expect(w.drop([file], on: home + "/Empty", all) == .move)
        #expect(w.drop([file], on: home + "/Empty", .copy) == .copy)
        #expect(w.drop([file], on: home + "/Documents", all) == [], "It is there already")
        #expect(w.drop([file], on: home + "/Documents", .copy) == .copy, "With Option it is duplicated")
        #expect(w.drop([home + "/Documents"], on: home + "/Documents/Notes", all) == [], "Not into itself")
        #expect(w.drop([home + "/Documents"], on: home + "/Documents", all) == [])
        #expect(w.drop([file], on: home + "/.Trash", all) == .move)
        #expect(w.drop([], on: home, all) == [] && w.drop([file], on: nil, all) == [])
    }
    @Test func filesOnAPasteboard() async {
        let s = await Stage.changing(), board = NSPasteboard(name: .init("theke-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let paths = ["/Documents/plan.txt", "/Documents/Notes"].map { s.home.path + $0 }
        for n in 1...2 {
            board.clearContents()
            board.writeObjects(paths.prefix(n).map { NSURL(fileURLWithPath: $0) })
            #expect(s.outside.files(on: board) == Array(paths.prefix(n)) && s.outside.files(on: board).count == n)
        }
        board.clearContents()
        board.setString("no file", forType: .string)
        #expect(s.outside.files(on: board) == [])
    }
    @Test func heldOverRowsAndPlaces() async throws {
        let s = await Stage.changing(at: "Documents"), list = s.window.list, side = s.window.sidebar
        let held = HeldFiles([s.home.path + "/Downloads/one.jpg"])
        defer { held.end() }
        let folder = list.rect(0), file = list.rect(1)
        #expect(list.draggingUpdated(held.over(list, 80, file.midY)) == .move)
        s.picture("drop-here")
        #expect(list.draggingUpdated(held.over(list, 80, folder.midY)) == .move)
        s.picture("drop-row")
        #expect(list.performDragOperation(held.over(list, 80, folder.midY)))
        await s.settle()
        #expect(s.has("Documents/Notes/one.jpg") && !s.has("Downloads/one.jpg") && s.rows == ["Notes", "plan.txt"])

        // Its own folder can't take it, and the folder around it has it already.
        let own = HeldFiles([s.home.path + "/Documents/Notes"])
        defer { own.end() }
        #expect(list.draggingUpdated(own.over(list, 80, folder.midY)) == [] && !list.performDragOperation(own.over(list, 80, folder.midY)))

        let trash = try #require(side.zones.first { $0.name == "Trash" }?.rect), plan = HeldFiles([s.home.path + "/Documents/plan.txt"])
        defer { plan.end() }
        #expect(side.draggingUpdated(plan.over(side, trash.midX, trash.midY)) == .move)
        s.picture("drop-trash")
        #expect(side.performDragOperation(plan.over(side, trash.midX, trash.midY)))
        await s.settle()
        #expect(s.has(".Trash/plan.txt") && s.rows == ["Notes"])
    }
    @Test func droppingMoves() async {
        let s = await Stage.changing(at: "Documents"), home = s.home.path
        #expect(s.window.dropped([home + "/Downloads/one.jpg"], on: home + "/Documents", [.copy, .move]))
        await s.settle()
        #expect(s.rows == ["Notes", "one.jpg", "plan.txt"] && s.selected == ["one.jpg"] && !s.has("Downloads/one.jpg"))
        #expect(s.window.dropped([home + "/Documents/one.jpg"], on: home + "/.Trash", [.copy, .move]))
        await s.settle()
        #expect(s.rows == ["Notes", "plan.txt"] && s.has(".Trash/one.jpg"))
    }
    @Test func theRowUnderThePointerIsTheGoalIfItIsAFolder() async {
        let s = await Stage.changing(at: "Documents")
        #expect(s.window.folder(in: s.window.list, at: 0) == s.home.path + "/Documents/Notes")
        #expect(s.window.folder(in: s.window.list, at: 1) == s.home.path + "/Documents")
        #expect(s.window.folder(in: s.window.list, at: nil) == s.home.path + "/Documents")
    }
    @Test func draggingTakesTheSelectionOrTheRow() async throws {
        let s = await Stage.changing(at: "Downloads"), list = s.window.list
        func event(_ type: NSEvent.EventType, _ row: Int, _ dx: CGFloat = 0) throws -> NSEvent {
            let r = list.rect(row), at = list.convert(NSPoint(x: r.minX + 60 + dx, y: r.midY), to: nil)
            return try #require(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        await s.press("cmd+a")
        list.mouseDown(with: try event(.leftMouseDown, 1))
        list.mouseDragged(with: try event(.leftMouseDragged, 1, 2))
        #expect(!s.outside.notes.contains { $0.hasPrefix("drag") }, "A small shake is no drag")
        list.mouseDragged(with: try event(.leftMouseDragged, 1, 20))
        #expect(s.outside.notes.last?.components(separatedBy: " ").count == 4)
        await s.press("escape")
        list.mouseDown(with: try event(.leftMouseDown, 2))
        list.mouseDragged(with: try event(.leftMouseDragged, 2, 20))
        #expect(s.outside.notes.last == "drag \(s.home.path)/Downloads/\(s.rows[2])")
        #expect(list.pictures([0, 1]).count == 2)
    }

    /// The same in columns, where the rows of the folder in front are in one of several lists.
    @Test func inColumns() async throws {
        let s = await Stage.changing()
        await s.press("z c l G r")
        #expect(s.folder == "/Documents")
        let field = try #require(s.window.renaming?.field)
        #expect(field.superview === s.window.active && field.text.stringValue == "plan.txt")
        await s.press("idea return")
        #expect(s.rows == ["Notes", "idea.txt"] && s.selected == ["idea.txt"], "\(s.rows)")
        await s.press("x g g l p")
        #expect(s.folder == "/Documents/Notes" && s.rows == ["a.md", "b.txt", "idea.txt"] && !s.has("Documents/idea.txt"), "\(s.folder) \(s.rows)")
        await s.press("d d")
        #expect(s.rows == ["a.md", "b.txt"] && s.has(".Trash/idea.txt"))
        await s.press("u u u")
        #expect(s.has("Documents/plan.txt") && !s.has(".Trash/idea.txt"))
        let first = try #require(s.window.columns.shownRows.first), row = try #require(first.model.row(named: "Empty"))
        #expect(s.window.folder(in: first, at: row) == s.home.path + "/Empty" && s.window.folder(in: first, at: nil) == s.home.path)
    }
    /// Leaving the folder ends the renaming, and nothing is renamed.
    @Test func goingAwayEndsRenaming() async {
        let s = await Stage.changing(at: "Documents")
        await s.press("G r")
        s.window.go(s.home.path + "/Downloads"); await s.settle()
        #expect(s.window.renaming == nil && s.has("Documents/plan.txt") && s.rows.count == 3)
    }

    @Test(arguments: ["row", "free space", "sidebar", "path", "button", "tab", "close tab", "new tab"]) func aClickSomewhereElseTakesTheNewName(place: String) async throws {
        let s = await Stage.changing(at: "Documents", vim: false)
        await s.press("cmd+t cmd+2")
        await s.press("down down f2")
        let old = try #require(s.cursor)
        for key in ["z", "z"] { await s.press(key) }
        let renamed = "zz" + (old.contains(".") ? "." + (old as NSString).pathExtension : "")
        #expect(s.window.renaming != nil)
        switch place {
        case "row": s.window.rows(s.window.list, pressed: 0, [])
        case "free space": s.window.rows(s.window.list, dragged: [])
        case "sidebar": s.window.sidebar.onOpen(try #require(s.window.sidebar.rows.first).place)
        case "path": s.window.top.onCrumb(s.home.path)
        case "button": s.window.top.run(.parent_folder)
        case "tab": s.window.tabs.onSelect(0)
        case "close tab": s.window.tabs.onClose(1)
        default: s.window.tabs.onNew()
        }
        await s.settle()
        #expect(s.window.renaming == nil)
        #expect(await s.until { s.has("Documents/" + renamed) }, "\(old) → \(renamed)")
        #expect(!s.has("Documents/" + old))
        if place == "row" { #expect(s.cursor != renamed, "the click stays where it was made") }
    }

    // MARK: While something else is being done

    /// Holds the worker before its first step until `go`.
    private func held(_ s: Stage) -> () -> Void {
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var isFirst = true
        s.app.changes.worker.hand.beforeChange = { _ in if isFirst { isFirst = false; gate.wait() } }
        return { gate.signal() }
    }
    private func press(_ keys: String, _ s: Stage) { for key in keys.split(separator: " ") { Press.send(String(key), to: s.window) } }

    @Test func aNameBeingTypedStaysWhenACopyEnds() async {
        let s = await Stage.changing(at: "Documents")
        s.outside.copyFiles([s.home.path + "/Downloads/one.jpg"])
        let go = held(s)
        press("p G r", s)
        go()
        #expect(await s.until { s.rows.contains("one.jpg") && !s.app.changes.isBusy })
        await s.settle()
        #expect(s.window.renaming != nil && s.selected == ["plan.txt"])
        await s.press("dd return")
        #expect(s.rows == ["Notes", "dd.txt", "one.jpg"] && !s.has(".Trash/one.jpg"), "\(s.rows)")
    }
    @Test func theSelectionStaysWhenACopyEnds() async {
        let s = await Stage.changing(at: "Documents")
        s.outside.copyFiles([s.home.path + "/Downloads/one.jpg"])
        let go = held(s)
        press("p G", s)
        go()
        #expect(await s.until { s.rows.contains("one.jpg") && !s.app.changes.isBusy })
        await s.settle()
        #expect(s.selected == ["plan.txt"])
    }
    /// The file whose name is being typed is gone: the letters are no commands.
    @Test func lettersOfANameThatIsGone() async {
        let s = await Stage.changing(at: "Documents")
        s.outside.patience = 1
        await s.press("G r")
        s.home.remove("Documents/plan.txt")
        s.pane.refresh(); await s.settle()
        #expect(s.window.renaming == nil && s.selected == [] && s.cursor == "Notes")
        await s.press("d d")
        #expect(s.has("Documents/Notes") && s.rows == ["Notes"])
        try? await Task.sleep(for: .milliseconds(1100))
        await s.press("cmd+backspace")
        #expect(s.has("Documents/Notes"), "nobody has chosen it")
        await s.press("G")
        #expect(s.selected == ["Notes"], "letters are commands again")
        await s.press("cmd+backspace")
        #expect(s.rows.isEmpty)
    }
    @Test func aQuestionDoesNotTakeLettersMeantForSomethingElse() async {
        let s = await clash()
        s.outside.patience = 600
        await s.press("p")
        #expect(s.question != nil)
        await s.press("r")
        #expect(s.question != nil && s.home.text("Empty/one.jpg") == "mine")
        // Pressed before the question came, but the program was busy and gets it only now.
        func r(ago: Double) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime - ago, windowNumber: 0, context: nil, characters: "r", charactersIgnoringModifiers: "r", isARepeat: false, keyCode: 15)!
        }
        s.outside.patience = 0
        s.window.ignoreLetters()
        #expect(s.window.handle(r(ago: 30)))
        await s.settle()
        #expect(s.question != nil && s.home.text("Empty/one.jpg") == "mine")
        #expect(s.window.handle(r(ago: 0)))
        #expect(await s.until { s.home.text("Empty/one.jpg") == "1" })
        await s.press("escape")
    }
    /// Another question is open, or a name is being typed: the new one waits for its turn.
    @Test func questionsComeOneAfterTheOther() async {
        let s = await clash()
        let go = held(s)
        press("p a N e", s)
        #expect(s.question?.first == "New folder in “Empty”")
        go()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(s.question?.first == "New folder in “Empty”" && s.window.question?.typed == "Ne")
        await s.press("escape")
        #expect(await s.until { s.question?.first.map { $0.hasPrefix("“one.jpg”") || $0.hasPrefix("“two.zip”") } == true })
        await s.press("cmd+.")
        #expect(await s.until { !s.app.changes.isBusy } && s.question == nil)
    }
    @Test func aPartlyDoneCopySaysSo() async {
        let s = await Stage.changing(at: "Downloads")
        await s.press("cmd+a y")
        s.home.remove("Downloads/one.jpg")
        s.window.go(s.home.path + "/Empty"); await s.settle()
        await s.press("p")
        #expect(s.status == "“one.jpg”: it no longer exists. 2 items completed", "\(s.status)")
    }
    @Test func aHiddenNewFileIsSaid() async {
        let s = await Stage.changing(at: "Documents")
        await s.press("A .env return")
        #expect(s.has("Documents/.env") && s.status.contains("hidden files are not shown. Period shows them"), "\(s.status)")
    }
    @Test func aRefusedUndoSaysHowToGoOn() async {
        let s = await Stage.changing(at: "Documents")
        await s.press("G c c")
        s.home.file("Documents/plan copy.txt", "edited")
        await s.press("u")
        #expect(s.status == "Copy “plan.txt” to “Documents”: “plan copy.txt”: it has been modified since. U again to undo the previous change", "\(s.status)")
    }

    // MARK: What is said stays to be read

    /// With "Merge" there are five answers. All of them are inside of the box, at any size.
    @Test(arguments: [(1000, 13), (560, 13), (1000, 20), (560, 20)]) func allAnswersFit(_ size: (width: Int, font: Int)) async {
        let t = TestFolder.ordinary()
        t.file("Empty/Notes/a.md", "mine")
        let s = await Stage.changing(t, config: "[look]\nfont_size = \(size.font)\n", at: "Documents", size: NSSize(width: size.width, height: 640))
        s.window.start(.copy([t.path + "/Documents/Notes", t.path + "/Documents/plan.txt"], to: t.path + "/Empty")); await s.settle()
        let view = s.window.question!, zones = view.makeZones()
        #expect(zones.count == 6)
        for (i, zone) in zones.enumerated() {
            #expect(view.box.insetBy(dx: 16, dy: 8).contains(zone.rect), "\(zone.name)")
            for other in zones[(i + 1)...] { #expect(!zone.rect.intersects(other.rect), "\(zone.name), \(other.name)") }
        }
        s.picture("merge-\(size.width)-\(size.font)")
        await s.press("escape")
    }
    @Test(arguments: [1000, 740]) func aLongReasonIsShownWhole(width: Int) async {
        let s = await Stage.changing(at: "Documents", size: NSSize(width: width, height: 640))
        await s.press("G d d")
        s.home.mode(".Trash", 0o300)
        defer { s.home.mode(".Trash", 0o700) }
        await s.press("u")
        #expect(s.question?.last?.contains("You can do it in Finder") == true && s.question?.last?.hasSuffix("to undo the previous change") == true, "\(s.question ?? []) \(s.status)")
        s.picture("trashclosed-\(width)")
        await s.press("escape")
        #expect(s.question == nil)
    }
    /// Someone may have gone away while it took long.
    @Test func aProblemAfterALongTimeStays() async {
        let s = await Stage.changing(at: "Downloads")
        s.outside.isLong = 0
        await s.press("G y")
        s.home.remove("Downloads/two.zip")
        s.window.go(s.home.path + "/Empty"); await s.settle()
        await s.press("p")
        #expect(s.question?.last?.contains("no longer exists") == true, "\(s.question ?? []) \(s.status)")
    }
    @Test func aPartlyDeletedFolderIsSaid() async {
        let s = await Stage.changing(at: "Empty")
        for n in 1...30 { s.home.file("Empty/dir/f\(n)", "x") }
        let shut = s.home.path + "/Empty/dir/shut"
        s.home.file("Empty/dir/shut/keep", "keep")
        func protect(_ on: Bool) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/chmod"); p.arguments = on ? ["+a", "everyone deny delete_child", shut] : ["-N", shut]; try! p.run(); p.waitUntilExit() }
        // Together with a folder that can only be read; otherwise it is seen before anything is deleted.
        protect(true); chmod(shut, 0o555); defer { chmod(shut, 0o755); protect(false) }
        s.pane.refresh(); await s.settle()
        await s.press("g g d D y")
        #expect(s.status == "“dir”: it was only partly deleted", "\(s.status) \(s.question ?? [])")
    }
    @Test func aCopyThatWasNotWholeIsSaid() async {
        let s = await Stage.changing(at: "Documents")
        s.app.changes.tell([.init(title: "Copy 3 items to “Empty”", damaged: ["one.jpg"])])
        #expect(s.question?.first == "Interrupted: Copy 3 items to “Empty”" && s.question?.last?.contains("“one.jpg” was incomplete") == true, "\(s.question ?? [])")
        await s.press("escape")
        s.app.changes.tell([.init(title: "Copy 3 items to “Empty”")])
        #expect(s.question == nil && s.status.contains("Interrupted"))
    }

    // MARK: Crashes

    @Test func anInterruptedChangeIsSortedOutAtTheStart() async {
        let s = await Stage.changing(at: "Documents")
        s.app.changes.recover()
        await s.settle()
        #expect(!s.has("Library/Application Support/\(Product.name)/changes"), "Nothing is made for someone who only looks")
        #expect(!s.status.contains("Interrupted"))
        await s.press("G c c")
        // The last note of a change says that it is over.
        let notes = "Library/Application Support/\(Product.name)/changes/1.jsonl", lines = s.home.text(notes)?.split(separator: "\n") ?? []
        #expect(lines.count > 2)
        s.home.file(notes, lines.dropLast().joined(separator: "\n") + "\n")
        s.app.changes.recover()
        await s.settle()
        #expect(s.status.contains("Interrupted"), "\(s.status)")
        await s.press("u")
        #expect(s.rows == ["Notes", "plan.txt"])
    }
}
