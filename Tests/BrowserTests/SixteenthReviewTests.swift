import BrowserCore
import Dispatch
@testable import FileWorker
import TestFolders
import Testing
@testable import Browser

@Suite(.serialized) @MainActor struct SixteenthReviewTests {
    /// Two windows, each with a copy that isn't done.
    private func twoBusyWindows() async -> (stage: Stage, first: BrowserController, second: BrowserController) {
        let t = TestFolder.ordinary(); t.file("Empty/plan.txt", "other")
        let s = await Stage.changing(t, vim: false), first = s.window!, second = s.app.openWindow([t.path + "/Downloads"]); await s.settle()
        first.start(.copy([t.path + "/Documents/plan.txt"], to: t.path + "/Empty")); second.start(.copy([t.path + "/Downloads/one.jpg"], to: t.path + "/Empty"))
        _ = await s.until { first.question != nil }
        #expect(s.app.changes.job(of: first) != nil && s.app.changes.job(of: second) != nil)
        return (s, first, second)
    }
    @Test func eachBusyWindowIsAskedForItself() async {
        let (s, first, second) = await twoBusyWindows()
        #expect(!first.windowShouldClose(first.window) && !second.windowShouldClose(second.window))
        #expect(second.windowShouldClose(second.window), "asked again, it closes")
        Press.send("escape", to: first); await s.settle()
    }
    @Test func theWindowThatOneClosesSaysWhyItStays() async {
        let (s, first, second) = await twoBusyWindows(), before = first.status.content.left
        #expect(!second.windowShouldClose(second.window))
        #expect(second.status.content.left.contains("one.jpg") && second.status.content.left.contains("Close it again"), "\(second.status.content.left)")
        #expect(first.status.content.left == before, "\(first.status.content.left)")
        Press.send("escape", to: first); await s.settle()
    }
    @Test func quittingTellsAllBusyWindowsOnce() async {
        let (s, first, second) = await twoBusyWindows()
        #expect(!s.app.mayEnd())
        #expect(first.status.content.left.contains("Close it again") && second.status.content.left.contains("Close it again"), "\(first.status.content.left) | \(second.status.content.left)")
        #expect(s.app.mayEnd())
        Press.send("escape", to: first); await s.settle()
    }
    /// The line about a copy that takes long must not cover why the window stays.
    @Test func theWarningIsSeenDuringALongCopy() async {
        let s = await Stage.changing(vim: false), gate = DispatchSemaphore(value: 0)
        s.app.changes.worker.hand.beforeChange = { _ in _ = gate.wait(timeout: .now() + 5) }
        s.window.start(.copy([s.home.path + "/Documents/plan.txt"], to: s.home.path + "/Empty"))
        #expect(await s.until { s.status.hasPrefix("Copy ") }, "\(s.status)")
        #expect(!s.window.windowShouldClose(s.window.window) && s.status.contains("Close it again"), "\(s.status)")
        #expect(s.window.status.content.progress != nil, "and it still goes on")
        s.window.unsay()
        #expect(s.status.hasPrefix("Copy "), "\(s.status)")
        for _ in 1...50 { gate.signal() }
        await s.settle()
    }
    /// Documents, before the user has been there: macOS would ask, so nobody counts what is in it.
    @Test func whatCouldNotBeCountedIsTold() async {
        let s = await Stage.changing(vim: false)
        s.pane.shown.setCursor(s.pane.shown.row(named: "Documents")!)
        s.window.run(.delete_for_good); _ = await s.until { s.window.question != nil }
        #expect(s.question?.contains { $0.contains("The contents will be deleted, too. They could not be counted.") } == true, "\(s.question ?? [])")
        Press.send("escape", to: s.window); await s.settle()
    }
}
