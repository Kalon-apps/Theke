import AppKit
import BrowserCore
@testable import FileWorker
import TestFolders
import Testing
@testable import Browser

/// Long copies: pause and go on, those that wait, speed and time left.
@Suite(.serialized) @MainActor struct LongCopyTests {
    /// Holds the worker just before its first change, until `release` is called.
    private final class Hold: @unchecked Sendable {
        private let gate = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var waiting = false, done = false
        var isWaiting: Bool { lock.withLock { waiting } }
        func pass() {
            guard lock.withLock({ defer { waiting = !done }; return !done }) else { return }
            _ = gate.wait(timeout: .now() + 10)
        }
        func release() {
            lock.withLock { done = true }
            gate.signal()
        }
    }
    private func stage() async -> (Stage, Hold) {
        let s = await Stage.changing(at: "Downloads", vim: false)
        let hold = Hold()
        s.app.changes.worker.hand.beforeChange = { _ in hold.pass() }
        return (s, hold)
    }
    /// The line shows a copy after a moment; with nothing to tell nobody draws it again, so the test does.
    private func shows(_ s: Stage) -> Bool {
        s.window.showStatus()
        return s.window.status.content.progress != nil
    }
    private func copy(_ s: Stage, _ name: String) { s.window.start(.copy([s.home.path + "/Downloads/" + name], to: s.home.path + "/Empty")) }

    @Test func aPausedCopyStandsAndGoesOn() async {
        let (s, hold) = await stage()
        copy(s, "one.jpg")
        #expect(await s.until { hold.isWaiting })
        await s.press("cmd+alt+.")
        hold.release()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(!s.has("Empty/one.jpg") && s.app.changes.isBusy && !s.app.changes.keepsAwake)
        #expect(s.status.hasPrefix("Paused: Copy “one.jpg”") && s.window.status.content.pause == true, "\(s.status)")
        s.picture("paused")
        await s.press("cmd+alt+.")
        await s.settle()
        #expect(s.has("Empty/one.jpg") && !s.app.changes.isBusy)
    }
    @Test func aPausedCopyCanBeStopped() async {
        let (s, hold) = await stage()
        copy(s, "one.jpg")
        #expect(await s.until { hold.isWaiting })
        await s.press("cmd+alt+.")
        hold.release()
        await s.press("cmd+.")
        await s.settle()
        #expect(!s.has("Empty/one.jpg") && !s.app.changes.isBusy && !s.app.changes.keepsAwake)
        #expect(try! FileManager.default.contentsOfDirectory(atPath: s.home.path + "/Empty") == [], "nothing half done stays")
    }
    @Test func closingWhilePausedAsksAsAlways() async {
        let (s, hold) = await stage()
        copy(s, "one.jpg")
        #expect(await s.until { hold.isWaiting })
        await s.press("cmd+alt+.")
        hold.release()
        #expect(!s.window.windowShouldClose(s.window.window))
        #expect(s.app.changes.isBusy)
        #expect(s.window.windowShouldClose(s.window.window))
        s.window.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        await s.settle()
        #expect(!s.app.changes.isBusy)
    }
    @Test(arguments: [true, false]) func oneThatWaitsCanBeStoppedByItself(dark: Bool) async {
        let s = await Stage.changing(at: "Downloads", dark: dark, vim: false)
        let hold = Hold()
        s.app.changes.worker.hand.beforeChange = { _ in hold.pass() }
        copy(s, "one.jpg")
        copy(s, "two.zip")
        copy(s, "three.jpg")
        #expect(await s.until { hold.isWaiting && shows(s) })
        #expect(s.window.status.content.waiting == 2)
        s.picture(dark ? "waiting" : "waiting-light")
        s.window.status.onWaiting()
        s.picture(dark ? "waiting-list" : "waiting-list-light")
        // Without waiting for all to be done, which it isn't.
        for key in ["down", "return"] { Press.send(key, to: s.window) }
        #expect(s.app.changes.jobs.map(\.title) == ["Copy “one.jpg” to “Empty”", "Copy “three.jpg” to “Empty”"])
        hold.release()
        await s.settle()
        #expect(s.has("Empty/one.jpg") && !s.has("Empty/two.zip") && s.has("Empty/three.jpg"))
    }
    @Test func speedAndTimeLeftAreSaidAfterAWhile() async {
        let s = await Stage.changing(at: "Downloads", vim: false)
        s.outside.paceAfter = 0.1
        let hold = Hold()
        s.app.changes.worker.hand.beforeChange = { _ in hold.pass() }
        copy(s, "one.jpg")
        #expect(await s.until { hold.isWaiting && shows(s) })
        let job = s.app.changes.jobs[0]
        func tell(_ done: Int64) { s.app.changes.tell(job, .init(title: job.title, name: "film.mov", part: Double(done) / 4e9, done: done, total: 4_000_000_000)) }
        tell(100_000_000)
        #expect(s.window.status.content.pace == "")
        try? await Task.sleep(for: .milliseconds(200))
        tell(200_000_000)
        #expect(s.window.status.content.pace.contains("/s  ·  about"), "\(s.window.status.content.pace)")
        s.picture("pace")
        hold.release()
        await s.settle()
    }
}
