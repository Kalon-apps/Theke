import AppKit
import BrowserCore
@testable import FileWorker
import TestFolders
import Testing
@testable import Browser

/// What the seventh reviewer of changing files found.
@Suite(.serialized) @MainActor struct SeventhReviewTests {
    private func stage(size: NSSize = NSSize(width: 1000, height: 640)) async -> Stage {
        let t = TestFolder()
        for n in ["a.txt", "b.txt", "c.txt", "d.txt"] { t.file("D/" + n, n) }
        t.folder("E"); t.folder("F")
        return await Stage.changing(t, at: "D", size: size, vim: false)
    }
    /// The worker waits before its change number `which` until the gate is opened.
    private func hold(_ s: Stage, at which: Int = 1) -> DispatchSemaphore {
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var n = 0
        s.app.changes.worker.hand.beforeChange = { _ in n += 1; if n == which { _ = gate.wait(timeout: .now() + 20) } }
        return gate
    }
    private func click(_ s: Stage, _ row: Int, _ flags: NSEvent.ModifierFlags = []) async {
        let list = s.window.list, at = CGPoint(x: 60, y: list.rect(row).midY)
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: list.convert(at, to: nil), modifierFlags: flags, timestamp: 0, windowNumber: list.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        list.mouseDown(with: event(.leftMouseDown)); list.mouseUp(with: event(.leftMouseUp)); await s.settle()
    }

    @Test(arguments: ["cmd+w", "cmd+shift+w", "button of the tab"]) func closingTheLastTabDoesNotStopACopySilently(how: String) async {
        let s = await stage(), gate = hold(s, at: 3)
        s.window.start(.copy(["a.txt", "b.txt", "c.txt", "d.txt"].map { s.home.path + "/D/" + $0 }, to: s.home.path + "/E"))
        #expect(await s.until { s.app.changes.job(of: s.window) != nil })
        func close() { if how.hasPrefix("cmd") { Press.send(how, to: s.window) } else { s.window.closeTab(0) } }
        close()
        #expect(!s.window.isClosed && s.status.contains("Close it again to stop") && s.app.closedTabs.isEmpty, "\(s.status)")
        gate.signal(); await s.settle()
        #expect(s.has("E/d.txt"))
        close()
        #expect(s.window.isClosed)
    }
    @Test func whatIsRenamedIsWhatIsSelected() async {
        let s = await stage()
        await click(s, 0); await click(s, 2, .command); await click(s, 2, .command)
        #expect(s.selected == ["a.txt"] && s.cursor == "c.txt")
        await s.press("cmd+r")
        #expect(s.window.renaming?.name == "a.txt")
    }
    @Test func whatIsCutMeanwhileStaysCut() async {
        let s = await stage()
        await s.press("home cmd+x"); s.window.go(s.home.path + "/E"); await s.settle()
        let gate = hold(s)
        Press.send("cmd+v", to: s.window)
        #expect(await s.until { s.app.changes.job(of: s.window) != nil })
        s.app.outside.copyFiles([s.home.path + "/D/b.txt"])
        s.app.changes.setCut([s.home.path + "/D/b.txt"])
        gate.signal(); await s.settle()
        #expect(s.app.changes.isCut([s.home.path + "/D/b.txt"]) && s.has("E/a.txt"))
    }
    @Test func hidingHiddenFilesSelectsNothingElse() async {
        let s = await stage()
        s.home.file("D/.hidden", "h")
        s.window.run(.toggle_hidden); await s.settle(); s.window.pane.refresh(); await s.settle()
        s.window.pane.shown.setCursor(s.rows.firstIndex(of: ".hidden"))
        #expect(s.selected == [".hidden"])
        s.window.run(.toggle_hidden); await s.settle()
        #expect(s.selected.isEmpty && s.rows.count == 4 && s.cursor != nil)
    }
    @Test func anOpenQuestionTakesTheNewColours() async {
        let s = await stage()
        await s.press("cmd+shift+n")
        _ = try? s.app.set([.init(section: "look", name: "appearance", value: "\"light\"")])
        await s.settle()
        let view = s.window.question!, field = view.subviews.compactMap { $0 as? NSTextField }.first!
        #expect(view.look === s.window.look && field.textColor == s.window.look.palette[.text].nsColor)
        s.picture("review7-question-light")
    }
    @Test(arguments: ["x/y", "x:y"]) func aNameThatCanNotBeStaysInItsField(name: String) async {
        let s = await stage()
        await s.press("home cmd+r")
        let field = s.window.renaming!.field
        field.text.stringValue = name
        await s.press("return")
        #expect(s.window.renaming != nil && field.text.stringValue == name && s.status.contains(name.contains("/") ? "“/”" : "“:”"), "\(s.status)")
        await s.press("escape")
        #expect(s.window.renaming == nil && s.has("D/a.txt"))
    }
    @Test func withoutATrashItSaysWhatElseThereIs() async {
        let s = await stage()
        (s.outside.trash as! StandInTrash).trouble = .noTrash
        await s.press("home cmd+backspace")
        #expect(s.status.contains("Option + Cmd + Backspace"), "\(s.status)")
        await s.press("cmd+a cmd+backspace")
        #expect(s.question?.contains { $0.contains("Option + Cmd + Backspace") } == true, "\(s.question ?? [])")
    }
    @Test(arguments: [NSSize(width: 460, height: 320), NSSize(width: 1000, height: 640)]) func aLongListFitsIntoTheWindow(size: NSSize) async {
        let t = TestFolder()
        for i in 1...12 { t.file("D/Report number \(i) of the housing association with a very long name indeed.pdf", "x") }
        t.folder("E")
        let s = await Stage.changing(t, at: "D", size: size, vim: false)
        await s.press("cmd+a cmd+c"); s.window.go(t.path + "/E"); await s.settle()
        t.remove("D"); t.folder("D")
        await s.press("cmd+v")
        let view = s.window.question!
        #expect(view.bounds.insetBy(dx: 8, dy: 8).contains(view.box) && view.zones.allSatisfy { view.box.contains($0.rect) }, "\(view.box) \(view.zones.map(\.rect))")
        s.picture("review7-list-\(Int(size.width))")
    }
}
