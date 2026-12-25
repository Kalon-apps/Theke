import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser
@testable import FileWorker

/// What the fifth reviewer of changing files found: only what somebody has chosen is ever changed.
@Suite(.serialized) @MainActor struct FifthReviewTests {
    private func home(_ names: String...) -> TestFolder {
        let t = TestFolder()
        for name in names { t.file("D/" + name, name) }
        return t
    }
    private func stage(_ t: TestFolder, at: String = "D") async -> Stage { await Stage.changing(t, at: at, vim: false) }
    private func mouse(_ view: NSView, _ type: NSEvent.EventType, _ at: CGPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: view.convert(at, to: nil), modifierFlags: [], timestamp: 0, windowNumber: view.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    private func again(_ s: Stage) async { s.pane.refresh(); await s.settle() }

    // MARK: The folder changes by itself

    /// A browser gives "film.download" its final name while it is selected.
    @Test func theNextFileIsNotChosenWhenTheSelectedOneGoes() async {
        let t = home("film.download", "thesis.txt", "zebra.txt"), s = await stage(t)
        #expect(s.selected == ["film.download"])
        rename(t.path + "/D/film.download", t.path + "/D/a film.mov")
        await again(s)
        #expect(s.selected == [] && s.cursor == "thesis.txt")
        s.picture("nothing chosen")
        await s.press("cmd+backspace")
        #expect(s.has("D/thesis.txt") && s.status == "No items selected", "\(s.status)")
        await s.press("cmd+r")
        #expect(s.window.renaming == nil)
        await again(s)
        await s.press("cmd+backspace")
        #expect(s.has("D/thesis.txt"), "also after another reading")
        // The first Return only shows what is there now.
        await s.press("return")
        #expect(s.selected == ["thesis.txt"] && !s.outside.notes.contains { $0.contains("thesis") })
        await s.press("cmd+backspace")
        #expect(!s.has("D/thesis.txt"))
    }
    @Test func afterOnesOwnTrashingTheNextFileIsChosen() async {
        let s = await stage(home("a", "b", "c", "d"))
        await s.press("cmd+backspace")
        #expect(s.rows == ["b", "c", "d"] && s.selected == ["b"])
        await s.press("cmd+backspace")
        #expect(s.rows == ["c", "d"] && s.selected == ["c"])
    }
    @Test func theMenuBelongsToTheFileItWasOpenedFor() async {
        let t = home("film.download", "thesis.txt", "zebra.txt"), s = await stage(t)
        let menu = s.window.rows(s.window.list, menuFor: 0)!
        t.remove("D/film.download")
        await again(s)
        await s.press("down")
        for title in [Command.trash.title, "Cut", Command.duplicate.title, Command.rename.title] {
            let line = menu.items.first { $0.title == title }!
            _ = line.target?.perform(line.action)
            await s.settle()
        }
        #expect(s.rows == ["thesis.txt", "zebra.txt"] && s.window.renaming == nil && s.status.contains("just changed"), "\(s.status)")
    }
    @Test func aDragTakesTheFileThatWasPressed() async {
        let t = home("b", "c", "d"), s = await stage(t), list = s.window.list, at = list.rect(1).midY
        list.mouseDown(with: mouse(list, .leftMouseDown, CGPoint(x: 60, y: at)))
        t.file("D/a", "a")
        await again(s)
        list.mouseDragged(with: mouse(list, .leftMouseDragged, CGPoint(x: 90, y: at)))
        #expect(s.outside.notes.last == "drag " + t.path + "/D/c")
    }
    @Test func aDragOfAFileThatIsGoneDoesNothing() async {
        let t = home("b", "c", "d"), s = await stage(t), list = s.window.list, at = list.rect(2).midY
        list.mouseDown(with: mouse(list, .leftMouseDown, CGPoint(x: 60, y: at)))
        t.remove("D/d")
        await again(s)
        list.mouseDragged(with: mouse(list, .leftMouseDragged, CGPoint(x: 90, y: at)))
        #expect(!s.outside.notes.contains { $0.hasPrefix("drag") })
    }
    @Test func aDropOnAFolderThatIsGoneDoesNothing() async {
        let t = TestFolder()
        for name in ["b", "c", "d"] { t.folder("D/" + name) }
        t.file("x", "x")
        let s = await stage(t), list = s.window.list, at = list.rect(2).midY, held = HeldFiles([t.path + "/x"])
        defer { held.end() }
        #expect(list.draggingUpdated(held.over(list, 80, at)) != [])
        t.remove("D/d")
        await again(s)
        #expect(!list.performDragOperation(held.over(list, 80, at)))
        await s.settle()
        #expect(s.has("x") && !s.has("D/x"))
    }

    // MARK: Links and names

    @Test func whatIsPastedInALinkedFolderIsSelected() async {
        let t = home("a", "z")
        t.file("q", "q")
        t.link("link", to: t.path + "/D")
        let s = await stage(t, at: "link")
        s.outside.copyFiles([t.path + "/q"])
        await s.press("cmd+v")
        #expect(s.has("D/q") && s.selected == ["q"], "\(s.status)")
        await s.press("cmd+r"); await s.press("kiwi"); await s.press("return")
        #expect(s.has("D/kiwi") && s.selected == ["kiwi"])
    }
    @Test func aTakenNameLeavesTheFieldOpen() async {
        let s = await stage(home("a", "b", "z"))
        await s.press("cmd+r")
        s.window.renaming!.field.text.stringValue = "b"
        await s.press("return")
        #expect(s.window.renaming?.field.text.stringValue == "b" && s.status.contains("An item named “b” already exists"), "\(s.status)")
        s.picture("taken name")
        s.window.renaming!.field.text.stringValue = "c"
        await s.press("return")
        #expect(s.window.renaming == nil && s.rows == ["b", "c", "z"] && s.selected == ["c"])
    }
    @Test func aCopyOfAnOddNameStaysInItsFolder() async {
        let t = TestFolder()
        t.folder("D/E")
        close(open(t.path + "/D/E/\u{301}x", O_CREAT | O_WRONLY, 0o644))
        let s = await stage(t, at: "D/E")
        await s.press("cmd+d")
        func inside(_ folder: String) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: t.path + "/" + folder)) ?? [] }
        #expect(inside("D/E").count == 2 && inside("D") == ["E"], "\(s.status)")
    }

    // MARK: What is said

    @Test func returnIsShownOnTheAnswerItGives() async {
        let t = home("a")
        t.file("a", "other")
        let s = await stage(t)
        s.outside.copyFiles([t.path + "/a"])
        await s.press("cmd+v")
        #expect(s.question != nil)
        s.picture("return on the answer")
        await s.press("escape")
    }
    @Test func aWaitingOriginalIsToldOnce() async {
        let s = await stage(home("a"))
        s.app.changes.tell([.init(title: "Move “a” to “Stick”", waiting: "/x/.theke-1/a")])
        #expect(s.question != nil)
        await s.press("escape")
        s.app.changes.tell([.init(title: "Move “a” to “Stick”", waiting: "/x/.theke-1/a")])
        #expect(s.question == nil)
    }
    @Test func whatWasReplacedByADamagedCopyIsNamed() async {
        let s = await stage(home("a"))
        var one = Worker.Interrupted(title: "Copy “a” to “Stick”")
        one.damaged = ["a"]
        one.replaced = [.init(name: "a", isBack: true)]
        s.app.changes.tell([one])
        #expect(s.question?.joined().contains("back in its place") == true, "\(s.question ?? [])")
        s.picture("replaced is back")
    }
}
