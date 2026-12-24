import AppKit
import TestFolders
import Testing
@testable import Browser

private final class Giver: NSObject, NSFilePromiseProviderDelegate {
    func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType type: String) -> String { "name" }
    func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL) async throws {}
}

/// Things dropped that are not files yet. macOS hands promised files over only in a real drag, so what the other program writes is a stand-in here.
@Suite(.serialized) @MainActor struct ReceivingTests {
    private func stage(_ config: String = "") async -> Stage {
        let s = await Stage.changing(.ordinary(), config: config, vim: false)
        s.home.folder("passing"); s.outside.landingPlace = s.home.path + "/passing"
        return s
    }
    /// Another program that promises files, and writes only those with a text.
    private func promise(_ s: Stage, _ files: [(name: String, text: String?)]) -> FakeDrag {
        let drag = FakeDrag([])
        drag.board.clearContents()
        drag.board.writeObjects(files.map { _ in NSFilePromiseProvider(fileType: "public.data", delegate: giver) })
        s.outside.handOver = { folder in
            files.compactMap { file in file.text.map { try! Data($0.utf8).write(to: URL(fileURLWithPath: folder + "/" + file.name)); return folder + "/" + file.name } }
        }
        return drag
    }
    private let giver = Giver()
    private func over(_ s: Stage, _ name: String, _ drag: FakeDrag) -> FakeDrag {
        let list = s.window.list, rect = list.rect(s.pane.shown.row(named: name)!)
        return drag.at(NSPoint(x: rect.midX, y: rect.midY), in: list)
    }

    @Test func promisedFilesArrive() async {
        let s = await stage(), drag = promise(s, [("letter.pdf", "a letter"), ("photo.jpg", "a photo")])
        #expect(s.window.list.draggingUpdated(over(s, "Empty", drag)) == .copy)
        #expect(s.window.list.performDragOperation(over(s, "Empty", drag)))
        #expect(await s.until { s.has("Empty/letter.pdf") && s.has("Empty/photo.jpg") }, "\(s.status)")
        await s.settle()
        #expect(s.home.text("Empty/letter.pdf") == "a letter")
        #expect((try? FileManager.default.contentsOfDirectory(atPath: s.home.path + "/passing")) == [], "nothing is left on the way")
        await s.press("cmd+z")
        #expect(!s.has("Empty/letter.pdf") && !s.has("Empty/photo.jpg"))
    }
    @Test func whatIsNotHandedOverIsSaid() async {
        let s = await stage(), drag = promise(s, [("gone.txt", nil)])
        #expect(s.window.list.draggingUpdated(over(s, "Empty", drag)) == .copy)
        #expect(s.window.list.performDragOperation(over(s, "Empty", drag)))
        #expect(await s.until { s.status.contains("did not hand anything over") }, "\(s.status)")
        #expect(!s.has("Empty/gone.txt"))
    }
    @Test func aPartThatIsMissingIsSaid() async {
        let s = await stage(), drag = promise(s, [("one.txt", "one"), ("gone.txt", nil)])
        _ = s.window.list.draggingUpdated(over(s, "Empty", drag))
        #expect(s.window.list.performDragOperation(over(s, "Empty", drag)))
        #expect(await s.until { s.has("Empty/one.txt") && s.status.contains("Not everything was handed over") }, "\(s.status)")
    }
    /// One sees that it still waits, and is told when nothing comes. No half file stays, neither here nor on the way.
    @Test func anOtherProgramThatNeverAnswers() async {
        let s = await stage(), drag = promise(s, [("slow.bin", nil)])
        (s.outside.isHandingOver, s.outside.handingOver) = (false, 0.6)
        let hand = s.outside.handOver
        s.outside.handOver = { folder in try! Data("half".utf8).write(to: URL(fileURLWithPath: folder + "/slow.bin")); return hand(folder) }
        #expect(s.window.list.draggingUpdated(over(s, "Empty", drag)) == .copy && s.window.list.performDragOperation(over(s, "Empty", drag)))
        #expect(s.status == "Waiting for a file from the other program…")
        // As long as something comes, one goes on waiting.
        let way = s.home.path + "/passing", folder = try! FileManager.default.contentsOfDirectory(atPath: way)[0]
        for n in 1...4 { try? await Task.sleep(for: .milliseconds(500)); try? Data(String(repeating: "x", count: n * 100).utf8).write(to: URL(fileURLWithPath: way + "/" + folder + "/slow.bin")) }
        #expect(s.status.hasPrefix("Waiting"))
        #expect(await s.until { s.status.contains("did not hand anything over") }, "\(s.status)")
        #expect((try? FileManager.default.contentsOfDirectory(atPath: s.home.path + "/Empty")) == [] && (try? FileManager.default.contentsOfDirectory(atPath: s.home.path + "/passing")) == [])
    }
    @Test func aTextAndAPictureBecomeFiles() async {
        let s = await stage(), drag = FakeDrag([])
        drag.board.clearContents(); drag.board.setString("some words", forType: .string)
        #expect(s.window.list.draggingUpdated(over(s, "Empty", drag)) == .copy && s.window.list.performDragOperation(over(s, "Empty", drag)))
        #expect(await s.until { ((try? FileManager.default.contentsOfDirectory(atPath: s.home.path + "/Empty")) ?? []).contains { $0.hasPrefix("Text ") } })
        // The address of a page is no text to keep.
        let link = FakeDrag([]); link.board.clearContents(); link.board.declareTypes([.URL, .string], owner: nil)
        link.board.setString("https://example.org", forType: .URL); link.board.setString("https://example.org", forType: .string)
        #expect(s.window.list.draggingUpdated(over(s, "Empty", link)) == [])
        #expect(!s.window.list.performDragOperation(over(s, "Empty", link)))
    }
    @Test func notWhereNothingMayChange() async {
        let s = await Stage(.ordinary(), vim: false), drag = FakeDrag([])
        drag.board.clearContents(); drag.board.setString("some words", forType: .string)
        #expect(s.window.list.draggingUpdated(over(s, "Empty", drag)) == [])
    }
    /// Out of one window into another one: both show it, and one step takes it back.
    @Test func betweenTwoWindows() async {
        let s = await stage(); s.window.run(.new_window); await s.settle()
        let other = s.app.windows.last!, file = s.home.path + "/Documents/plan.txt"
        #expect(other !== s.window)
        other.go(s.home.path + "/Empty"); s.window.go(s.home.path + "/Documents"); await s.settle()
        let list = other.list, drag = FakeDrag([file]).at(NSPoint(x: list.bounds.midX, y: list.bounds.maxY - 20), in: list)
        #expect(list.draggingUpdated(drag) == .move && list.performDragOperation(drag))
        #expect(await s.until { s.has("Empty/plan.txt") && !s.has("Documents/plan.txt") })
        await s.settle()
        #expect(other.pane.shown.row(named: "plan.txt") != nil && s.window.pane.shown.row(named: "plan.txt") == nil)
        other.run(.undo)
        #expect(await s.until { s.has("Documents/plan.txt") && !s.has("Empty/plan.txt") })
    }
    /// What has come whole is kept, also when the rest never comes.
    @Test func aPartThatNeverComesTakesNothingAway() async {
        let s = await stage(), drag = promise(s, [("one.txt", "one"), ("two.txt", "two"), ("never.txt", nil)])
        (s.outside.isHandingOver, s.outside.handingOver) = (false, 0.4)
        _ = s.window.list.draggingUpdated(over(s, "Empty", drag)); #expect(s.window.list.performDragOperation(over(s, "Empty", drag)))
        #expect(await s.until { s.has("Empty/one.txt") && s.has("Empty/two.txt") && s.status.contains("Not everything was handed over") }, "\(s.status)")
    }
    /// Closing asks once, as with a copy, and the half file goes with the program.
    @Test func leavingWhileItWaits() async {
        let s = await stage(), drag = promise(s, [("half.txt", "half")])
        (s.outside.isHandingOver, s.outside.handingOver) = (false, 1)
        _ = s.window.list.draggingUpdated(over(s, "Empty", drag)); #expect(s.window.list.performDragOperation(over(s, "Empty", drag)))
        #expect(!s.window.windowShouldClose(s.window.window) && s.status.contains("still hands something over"), "\(s.status)")
        #expect(s.app.applicationShouldTerminate(.shared) == .terminateNow, "asked again, it goes")
        s.app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        #expect((try? FileManager.default.contentsOfDirectory(atPath: s.home.path + "/passing")) == [])
        _ = await s.until { !s.status.hasPrefix("Waiting") && s.window.awaited == 0 }
    }
    @Test func notIntoAFolderInTheTrash() async {
        let s = await stage(), drag = FakeDrag([])
        drag.board.clearContents(); drag.board.setString("some words", forType: .string)
        s.home.folder(".Trash/old"); s.window.go(s.home.path + "/.Trash"); await s.settle()
        #expect(s.window.list.draggingUpdated(over(s, "old", drag)) == [])
    }
}
