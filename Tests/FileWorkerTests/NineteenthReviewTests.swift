import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// What an independent review of the items of the administrator found. Each of these failed before it was mended.
@Suite struct NineteenthReviewTests {
    let b = Bench(), window = StandInWindow()
    init() {
        b.folder.file("in/One.app/Contents/x", "one"); b.folder.mode("in/One.app", 0o1755)
        b.folder.file("in/two.txt", "two"); b.folder.mode("in/two.txt", 0o1644)
        b.folder.folder("out")
        AdministratorTests.prepare(b.worker, window)
    }
    private func exists(_ name: String) -> Bool { var s = stat(); return lstat(b.p(name), &s) == 0 }

    /// Reading a foreign item needs no rights, so a copy of it may replace one's own older copy, as before.
    @Test func aCopyOfAForeignItemMayReplace() {
        b.folder.file("out/two.txt", "older copy")
        var offered: Bool?
        let o = b.worker.perform(.copy([b.p("in/two.txt")], to: b.p("out")), ask: { offered = $0.canReplace; return ($0.canReplace ? .replace : .skip, false) })
        #expect(offered == true && window.asked == [], "\(o)")
    }
    /// Stop is pressed while the helper deletes. The item is gone, so that must be told.
    @Test func stoppedWhileItIsDeleted() {
        let path = b.p("in/One.app")
        let o = b.worker.perform(.deleteForGood([path]), goOn: { access(path, F_OK) == 0 })
        #expect(!exists("in/One.app"))
        #expect(o.count == 1, "gone for good, but told as: \(o)")
    }
    /// Nothing could be deleted, so nothing may have changed, the lock included.
    @Test func aRefusedDeletionLeavesTheLock() {
        b.folder.file("in/Locked.app/shut/x", "x"); b.folder.mode("in/Locked.app/shut", 0o555); b.folder.mode("in/Locked.app", 0o1755); b.folder.lock("in/Locked.app")
        let o = b.worker.perform(.deleteForGood([b.p("in/Locked.app")]))
        #expect(exists("in/Locked.app/shut/x") && o.count == 0)
        var s = stat(); lstat(b.p("in/Locked.app"), &s)
        #expect(s.st_flags & UInt32(UF_IMMUTABLE) != 0, "the lock is gone: \(o)")
    }
    /// While the window of macOS is open somebody puts a link to another folder where the goal was.
    @Test func theGoalIsTheOneThatWasConfirmed() {
        b.folder.folder("far")
        window.meanwhile = { [b] in rename(b.p("out"), b.p("was out")); b.folder.link("out", to: b.p("far")) }
        let o = b.worker.perform(.move([b.p("in/two.txt")], to: b.p("out")))
        #expect(!exists("far/two.txt"), "it went where the user has not sent it: \(o)")
    }
    /// The password was given for this folder, and then Merge is offered.
    @Test func whatIsOfferedWorks() {
        b.folder.file("in/Lib/a", "a"); b.folder.mode("in/Lib/a", 0o1644); b.folder.mode("in/Lib", 0o1755); b.folder.file("out/Lib/b", "b")
        var offered: Bool?
        let o = b.worker.perform(.move([b.p("in/Lib")], to: b.p("out")), ask: { offered = $0.canMerge; return ($0.canMerge ? .merge : .skip, false) })
        #expect(offered == false || o.problems == [], "asked \(window.asked.count) times, offered \(String(describing: offered)): \(o)")
    }
    @Test func noNewLineInTheSentence() {
        let name = "a\u{2028}Enter your password\u{2029}now"
        b.folder.file("in/" + name, "a"); b.folder.mode("in/" + name, 0o1644)
        _ = b.worker.perform(.trash([b.p("in/" + name)]))
        #expect(window.asked.first?.unicodeScalars.contains { $0.value == 0x2028 || $0.value == 0x2029 } == false, "\(window.asked)")
    }
    /// Without Full Disk Access the folder of the Trash can't be opened. That is known before the password.
    @Test func noPasswordForWhatCanNotWork() {
        b.trash.trouble = .noPermission
        let o = b.worker.perform(.trash([b.p("in/two.txt")]))
        #expect(window.asked == [], "asked for the password, and then: \(o.problems.map(\.trouble.reason))")
    }
    /// The notes lie in a file of the user that any program of the user can write to.
    @Test func theSentenceOfUndoIsAboutWhatIsMoved() throws {
        #expect(b.worker.perform(.move([b.p("in/two.txt")], to: b.p("out"))).problems == [])
        var changed = 0
        for case let name as String in try #require(FileManager.default.enumerator(atPath: b.p("notes"))) {
            let path = b.p("notes/" + name)
            guard let text = try? String(contentsOfFile: path, encoding: .utf8), text.contains("Move “two.txt” to “out”") else { continue }
            try text.replacingOccurrences(of: "Move “two.txt” to “out”", with: "Move “Numbers.app” to the Trash").write(toFile: path, atomically: true, encoding: .utf8)
            changed += 1
        }
        #expect(changed > 0)
        let again = Bench.worker(b.p("notes"), b.trash, b.path), window = StandInWindow()
        again.home = b.path
        AdministratorTests.prepare(again, window)
        let o = again.undo()
        #expect(window.asked.first?.contains("two.txt") == true || !exists("in/two.txt"), "asked \(window.asked), and moved two.txt: \(String(describing: o))")
    }
    /// Swapped while macOS asks: the sentence is about copying.
    @Test func theReasonFits() {
        window.meanwhile = { [b] in rename(b.p("in/two.txt"), b.p("in/elsewhere")); b.folder.file("in/two.txt", "other"); b.folder.mode("in/two.txt", 0o1644) }
        let o = b.worker.perform(.deleteForGood([b.p("in/two.txt")]))
        #expect(o.problems.first?.trouble.reason.contains("copied") == false, "\(o.problems.map(\.trouble.reason))")
    }
    /// They also say where to, so the whole path is in the sentence, and the user can say no.
    @Test func theSentenceOfUndoSaysWhereTo() throws {
        b.folder.folder("far")
        #expect(b.worker.perform(.move([b.p("in/two.txt")], to: b.p("out"))).problems == [])
        for case let name as String in try #require(FileManager.default.enumerator(atPath: b.p("notes"))) {
            let path = b.p("notes/" + name)
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            try text.replacingOccurrences(of: "in/two.txt", with: "far/two.txt").replacingOccurrences(of: "in\\/two.txt", with: "far\\/two.txt").write(toFile: path, atomically: true, encoding: .utf8)
        }
        let again = Bench.worker(b.p("notes"), b.trash, b.path), window = StandInWindow()
        again.home = b.path
        AdministratorTests.prepare(again, window)
        window.isAgreed = false
        #expect(again.undo()?.isStopped == true && !exists("far/two.txt") && exists("out/two.txt"))
        #expect(window.asked.first?.hasSuffix("/far”") == true, "\(window.asked)")
    }
    @Test func whatTheSentencesSay() {
        #expect(b.worker.perform(.rename(b.p("in/two.txt"), to: "2.txt")).problems == [] && b.worker.undo()?.problems == [])
        #expect(window.asked.last == "rename “2.txt” to “two.txt”")
        #expect(b.worker.perform(.move([b.p("in/One.app"), b.p("in/two.txt")], to: b.p("out"))).problems == [] && b.worker.undo()?.problems == [])
        #expect(window.asked.last?.hasPrefix("move “") == true && window.asked.last?.contains("One.app") == true && window.asked.last?.contains("two.txt") == true && window.asked.last?.hasSuffix("/in”") == true, "\(window.asked)")
        let long = String(repeating: "long ", count: 40) + "end"
        b.folder.file("in/" + long, "a"); b.folder.mode("in/" + long, 0o1644)
        #expect(b.worker.perform(.move([b.p("in/" + long)], to: b.p("out"))).problems == [] && b.worker.undo()?.problems == [])
        #expect(window.asked.last?.hasSuffix("/in”") == true, "a long name doesn't push the goal out of sight: \(window.asked.last ?? "")")
    }
    /// The Trash is another folder all of a sudden.
    @Test func theTrashIsTheOneThatWasThere() {
        b.folder.folder("far")
        window.meanwhile = { [b] in rename(b.p("trash"), b.p("was trash")); b.folder.link("trash", to: b.p("far")) }
        let o = b.worker.perform(.trash([b.p("in/two.txt")]))
        #expect(exists("in/two.txt") && !exists("far/two.txt") && o.problems.count == 1, "\(o)")
    }
    /// It ends without an answer while it deletes. Nobody knows how far it came, so nobody says that nothing happened.
    @Test func itEndsWhileItDeletes() {
        window.helper = Data("#!/bin/sh\necho ready\n/usr/bin/head -c 20 > /dev/null\n".utf8)
        let o = b.worker.perform(.deleteForGood([b.p("in/One.app")]))
        #expect(o.count == 0 && o.problems == [.init(name: "One.app", trouble: .partDeleted)], "\(o)")
    }
    /// It ends by itself after a while. Then nothing more is done, and the reason is said.
    @Test func whenTheRightsAreOver() throws {
        let source = try Folder(b.p("in")), facts = try #require(try source.facts("two.txt")), goal = try Folder(b.p("out"))
        window.helper = Data("#!/bin/sh\necho ready\n".utf8)
        let admin = try Administrator(window, [facts], purpose: "test")
        usleep(300_000)
        #expect(throws: Trouble.rightsAreOver) { try admin.move(source, "two.txt", facts, to: goal, "two.txt") }
        #expect(exists("in/two.txt"))
    }
}
