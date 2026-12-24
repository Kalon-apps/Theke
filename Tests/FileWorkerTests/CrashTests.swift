import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// The program ends before every single step of a change. The next start brings everything into order: each item is as it was or done, and undo leads back to the start.
@Suite struct CrashTests {
    static let victim = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path + "/.build/debug/Victim"
    /// How it ended: nil when it was killed.
    static func run(_ arguments: [String]) -> Int32? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: victim)
        p.arguments = arguments
        try! p.run()
        p.waitUntilExit()
        return p.terminationReason == .uncaughtSignal ? nil : p.terminationStatus
    }

    static func fill(_ b: Bench, _ out: String) {
        b.folder.file("in/a.txt", "new a"); b.folder.file("in/dir/b.txt", "new b"); b.folder.file("in/dir/deep/c.txt", "c"); b.folder.link("in/dir/link", to: "b.txt")
        b.folder.file(out + "/a.txt", "old a"); b.folder.file(out + "/dir/b.txt", "old b"); b.folder.file(out + "/dir/only.txt", "o")
    }

    @Test(arguments: ["copy replace", "copy merge", "copy keepBoth", "move replace", "move merge", "move keepBoth", "trash -", "undo -", "redo -"])
    func endedBeforeEveryStep(what: String) { CrashTests.tryAll(what) }

    /// With `disk`, the goal is on another disk.
    static func tryAll(_ what: String, on disk: (bench: Bench, path: String)? = nil) {
        let out = disk == nil ? "out" : "disk/out"
        let words = what.split(separator: " ").map(String.init)
        for step in 1...400 {
            let b = disk?.bench ?? Bench()
            if disk != nil { for old in ["in", "disk/out", "trash", "disk/trash", "notes"] where access(b.p(old), F_OK) == 0 { b.folder.remove(old) }; b.folder.folder("trash"); b.folder.folder("disk/trash") }
            fill(b, out)
            let origin = (b.tree("in"), b.tree(out))
            if words[0] == "undo" || words[0] == "redo" { _ = b.worker.perform(.move([b.p("in/a.txt"), b.p("in/dir")], to: b.p(out)), ask: { _ in (.replace, true) }) }
            if words[0] == "redo" { _ = b.worker.undo() }
            let start = (b.tree("in"), b.tree(out))
            let ended = run([b.path, b.p("notes"), b.p("trash"), "\(step)", words[0], words[1], b.p(out), b.p("in/a.txt"), b.p("in/dir")])
            let again = Bench.worker(b.p("notes"), b.trash, b.path)
            _ = again.recover()
            #expect(b.leftovers.isEmpty, "\(what), step \(step): \(b.leftovers)")
            #expect(again.recover().isEmpty)
            let now = ["in", out, "trash", "disk/trash"].flatMap { b.tree($0).values }.joined(separator: "\n")
            for text in ["new a", "new b", "old a", "old b", "file c ", "file o "] { #expect(now.contains(text), "\(what), step \(step): \(text) is gone") }
            if words[0] == "copy" || words[0] == "move" || words[0] == "trash" {
                if again.canUndo { let o = again.undo(); #expect(o?.problems == [], "\(what), step \(step): \(String(describing: o))") }
                #expect(b.tree("in") == start.0 && b.tree(out) == start.1, "\(what), step \(step), was killed: \(ended == nil)")
            } else {
                // What was turned around can be turned again, and the rest too, up to the very start.
                for _ in 0..<5 { guard let o = again.undo() else { break }; #expect(o.problems == [], "\(what), step \(step): \(o)") }
                #expect(b.tree("in") == origin.0 && b.tree(out) == origin.1, "\(what), step \(step), was killed: \(ended == nil)")
            }
            #expect(b.leftovers.isEmpty)
            if let ended {
                #expect(ended == 0 && step > 5, "\(what) needs \(step) steps")
                return
            }
        }
        Issue.record("it never came to an end")
    }

    /// After the crash, but before the next start, another program saves over the new item.
    @Test(arguments: ["copy", "move"]) func theOldOneIsKeptWhenTheNewOneIsSavedOver(what: String) {
        var wasExchanged = false
        for step in 1...60 {
            let b = Bench()
            CrashTests.fill(b, "out")
            let ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", what, "replace", b.p("out"), b.p("in/a.txt")])
            let isNew = b.folder.text("out/a.txt") == "new a"
            wasExchanged = wasExchanged || isNew && ended == nil
            b.folder.file("next", "saved")
            rename(b.p("next"), b.p("out/a.txt"))
            _ = Bench.worker(b.p("notes"), b.trash, b.path).recover()
            #expect(b.folder.text("out/a.txt") == "saved")
            if isNew { #expect(b.tree("trash").values.contains { $0.hasPrefix("file old a") }, "step \(step)") }
            #expect(b.leftovers.isEmpty, "step \(step)")
            if what == "copy" || !isNew { #expect(b.folder.text("in/a.txt") == "new a", "step \(step)") }
            if ended != nil { break }
        }
        #expect(wasExchanged)
    }

    @Test func deletingForGoodIsWholeOrNotAtAll() {
        for step in 1...60 {
            let b = Bench()
            CrashTests.fill(b, "out")
            let start = b.tree("in")
            let ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", "delete", "-", b.p("out"), b.p("in/dir")])
            _ = Bench.worker(b.p("notes"), b.trash, b.path).recover()
            let now = b.tree("in")
            #expect(now == start || now.keys.sorted() == ["", "/a.txt"], "step \(step): \(now)")
            #expect(b.leftovers.isEmpty)
            if ended != nil { return }
        }
        Issue.record("it never came to an end")
    }
}
