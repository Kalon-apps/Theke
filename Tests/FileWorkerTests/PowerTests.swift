import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// The power fails: the files are as they are at that moment, but the notes on the disk may be older. Every run ends the program before one of its steps
/// and then cuts the notes back, also in the middle of a line. Most of it takes minutes, so it runs with the test disks.
@Suite struct PowerTests {
    static let texts = ["new a", "new b", "old a", "old b", "file c ", "file o "]
    static let all = ["copy replace", "copy merge", "copy keepBoth", "move replace", "move merge", "move keepBoth", "trash -", "undo -", "redo -"]
    static let across = ["copy merge", "move replace", "move merge", "undo -", "redo -"]

    /// All that a change waits for is on the disk; only what was written after it may be missing. Then nothing is different from a crash.
    @Test(arguments: all) func theLastNotesAreMissing(what: String) { PowerTests.go(what) { b, w, start, origin, step in PowerTests.isAsAfterACrash(b, w, what, start, origin, step) } }
    @Test(.enabled(if: SmallDisk.areWanted)) func theLastNotesAreMissingWithAnotherDisk() {
        for what in PowerTests.across { PowerTests.onDisk { disk in PowerTests.go(what, on: disk) { b, w, start, origin, step in PowerTests.isAsAfterACrash(b, w, what, start, origin, step) } } }
    }

    /// A disk that did not keep to the order: also notes are missing that were waited for. Less can be undone then, but nothing is lost.
    @Test(.enabled(if: SmallDisk.areWanted), arguments: all) func theNotesAreMuchOlder(what: String) { PowerTests.go(what, isMuchOlder: true) { b, w, _, _, step in PowerTests.nothingIsLost(b, w, what, step) } }
    @Test(.enabled(if: SmallDisk.areWanted)) func theNotesAreMuchOlderWithAnotherDisk() {
        for what in PowerTests.across { PowerTests.onDisk { disk in PowerTests.go(what, on: disk, isMuchOlder: true) { b, w, _, _, step in PowerTests.nothingIsLost(b, w, what, step) } } }
    }

    /// Before the next start the person has saved over everything that is to be seen.
    @Test(.enabled(if: SmallDisk.areWanted), arguments: all, [false, true]) func whatWasSavedSinceStays(what: String, isMuchOlder: Bool) {
        PowerTests.go(what, isMuchOlder: isMuchOlder) { b, w, _, _, step in
            var saved: [String] = []
            for folder in ["in", "out"] { for (path, content) in b.tree(folder).sorted(by: { $0.key < $1.key }) where content.hasPrefix("file") && !path.contains("/.test-") {
                saved.append("saved \(saved.count)!")
                // One by writing into the file, one by putting a new one in its place.
                if saved.count % 2 == 0 { try! Data(saved.last!.utf8).write(to: URL(fileURLWithPath: b.p(folder) + path)) } else { let f = open(b.p(folder) + path, O_WRONLY | O_TRUNC); _ = write(f, saved.last!, saved.last!.utf8.count); close(f) }
            } }
            func look(_ when: String) {
                let now = (Array(b.tree("in").values) + Array(b.tree("out").values)).joined(separator: "\n")
                for text in saved { #expect(now.contains(text), "\(what), \(step), \(when): \(text) is gone") }
            }
            _ = w.recover(); look("after the start")
            for _ in 0..<4 { guard w.undo() != nil else { break }; look("after undo") }
        }
    }

    /// A plain copy to another disk: before it gets its name, the notes have arrived for sure, so the next start looks at it and takes a broken one away.
    @Test(.enabled(if: SmallDisk.areWanted)) func aBrokenCopyOnAnotherDiskIsFound() throws {
        PowerTests.onDisk { disk in
            let b = disk.bench
            b.folder.file("in/a.txt", String(repeating: "content ", count: 5000)); b.folder.folder("disk/out"); b.folder.folder("out")
            var arrived: [Int] = [], sure = 0
            func lines() -> [Data] {
                let notes = b.p("notes"), last = (try? FileManager.default.contentsOfDirectory(atPath: notes))?.compactMap { $0.hasSuffix(".jsonl") ? Int($0.dropLast(6)) : nil }.max() ?? 0
                return (FileManager.default.contents(atPath: notes + "/\(last).jsonl") ?? Data()).split(separator: 10)
            }
            b.worker.journal.onWait = { isSure in if isSure { sure += 1; arrived.append(lines().count) } }
            #expect(b.worker.perform(.copy([b.p("in/a.txt")], to: b.p("out"))).problems == [] && sure == 0, "on the same disk the order is enough")
            #expect(b.worker.perform(.copy([b.p("in/a.txt")], to: b.p("disk/out"))).problems == [] && sure > 0)
            // The notes as they were when they arrived, and the bytes did not.
            let left = arrived.max() ?? 0, path = b.p("disk/out/a.txt"), newest = (try! FileManager.default.contentsOfDirectory(atPath: b.p("notes"))).compactMap { $0.hasSuffix(".jsonl") ? Int($0.dropLast(6)) : nil }.max()!
            try! (Data(lines().prefix(left).joined(separator: [10])) + [10]).write(to: URL(fileURLWithPath: b.p("notes/\(newest).jsonl")))
            var s = stat(); stat(path, &s)
            let f = open(path, O_WRONLY); _ = [UInt8](repeating: 0, count: Int(s.st_size)).withUnsafeBytes { write(f, $0.baseAddress!, $0.count) }
            let times = [s.st_atimespec, s.st_mtimespec]; futimens(f, times); close(f)
            let found = Bench.worker(b.p("notes"), b.trash, b.path).recover()
            #expect(access(path, F_OK) != 0 && found.first?.damaged == ["a.txt"], "\(found)")
            #expect(access(b.p("in/a.txt"), F_OK) == 0)
        }
    }

    // MARK: How

    private static func onDisk(_ work: ((bench: Bench, path: String)) -> Void) {
        let keeper = Bench(), disk = SmallDisk(keeper, "APFS")
        defer { disk.takeAway() }
        work((keeper, disk.path))
    }
    private static func everything(_ b: Bench) -> String { ["in", "out", "disk/out", "trash", "disk/trash"].flatMap { b.tree($0).values }.joined(separator: "\n") }

    private static func isAsAfterACrash(_ b: Bench, _ w: Worker, _ what: String, _ start: [[String: String]], _ origin: [[String: String]], _ step: String) {
        _ = w.recover()
        #expect(b.leftovers.isEmpty, "\(what), \(step): \(b.leftovers)")
        #expect(w.recover().isEmpty)
        for text in texts { #expect(everything(b).contains(text), "\(what), \(step): \(text) is gone") }
        let isTurned = what == "undo -" || what == "redo -"
        for _ in 0..<(isTurned ? 5 : 1) { guard w.canUndo, let o = w.undo() else { break }; #expect(o.problems == [], "\(what), \(step): \(o)") }
        #expect(trees(b) == (isTurned ? origin : start), "\(what), \(step)")
        #expect(b.leftovers.isEmpty)
    }
    private static func nothingIsLost(_ b: Bench, _ w: Worker, _ what: String, _ step: String) {
        _ = w.recover()
        for text in texts { #expect(everything(b).contains(text), "\(what), \(step): \(text) is gone") }
        for _ in 0..<4 {
            let before = trees(b)
            guard let o = w.undo() else { break }
            for text in texts { #expect(everything(b).contains(text), "\(what), \(step), after undo: \(text) is gone") }
            // What it says is so.
            if o.count == 0 { #expect(!o.problems.isEmpty && trees(b) == before, "\(what), \(step): \(o)") } else { #expect(trees(b) != before, "\(what), \(step): \(o)") }
        }
    }
    private static func trees(_ b: Bench) -> [[String: String]] { ["in", "out", "disk/out"].map { b.tree($0) } }

    static func go(_ what: String, on disk: (bench: Bench, path: String)? = nil, isMuchOlder: Bool = false, _ check: (Bench, Worker, _ start: [[String: String]], _ origin: [[String: String]], String) -> Void) {
        let out = disk == nil ? "out" : "disk/out", words = what.split(separator: " ").map(String.init)
        var step = 1, cuts = 0
        while step < 400 {
            // How many lines are cut off depends on where it ended, so the same step is made again for each.
            var missing = 1, isOver = false, hasMore = true
            while hasMore {
                for isTorn in [false, true] {
                    let b = disk?.bench ?? Bench()
                    if disk != nil { for old in ["in", "disk/out", "trash", "disk/trash", "notes"] where access(b.p(old), F_OK) == 0 { b.folder.remove(old) }; b.folder.folder("trash"); b.folder.folder("disk/trash") }
                    CrashTests.fill(b, out)
                    let origin = trees(b)
                    if words[0] == "undo" || words[0] == "redo" { _ = b.worker.perform(.move([b.p("in/a.txt"), b.p("in/dir")], to: b.p(out)), ask: { _ in (.replace, true) }) }
                    if words[0] == "redo" { _ = b.worker.undo() }
                    let start = trees(b)
                    isOver = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", words[0], words[1], b.p(out), b.p("in/a.txt"), b.p("in/dir")]) != nil
                    guard let left = cut(b.p("notes"), missing, isTorn, isMuchOlder) else { hasMore = false; break }
                    cuts += 1
                    check(b, Bench.worker(b.p("notes"), b.trash, b.path), start, origin, "step \(step), \(missing) notes missing\(isTorn ? ", the next one half" : ""), \(left) left")
                }
                missing += 1
            }
            if isOver { break }
            step += 1
        }
        #expect(step > 5 && step < 400 && cuts > 1, "\(what): \(step) steps, \(cuts) cuts")
    }
    /// Cuts lines off the newest notes. Nil if so many can't be missing.
    private static func cut(_ notes: String, _ missing: Int, _ isTorn: Bool, _ isMuchOlder: Bool) -> Int? {
        let numbers = ((try? FileManager.default.contentsOfDirectory(atPath: notes)) ?? []).compactMap { $0.hasSuffix(".jsonl") ? Int($0.dropLast(6)) : nil }
        guard let last = numbers.max() else { return nil }
        let path = notes + "/\(last).jsonl", lines = FileManager.default.contents(atPath: path)!.split(separator: 10), left = lines.count - missing
        guard left >= 0 else { return nil }
        let wasWaitedFor = lines[left...].contains { line in
            switch try? JSONDecoder().decode(Line.self, from: line) { case .done, .turned, .written: return false; default: return true }
        }
        // Only the few last ones and none at all, or it would take forever.
        guard isMuchOlder ? missing <= 4 || left <= 1 : !wasWaitedFor else { return nil }
        var data = Data(lines[..<left].joined(separator: [10]))
        if left > 0 { data.append(10) }
        if isTorn { data.append(contentsOf: lines[left].prefix(lines[left].count / 2)) }
        try! data.write(to: URL(fileURLWithPath: path))
        return left
    }
}
