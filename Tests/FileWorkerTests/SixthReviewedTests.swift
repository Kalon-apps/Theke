import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// What the sixth reviewer of changing files found.
@Suite(.serialized) struct SixthReviewedTests {
    @Test func aNameOfNothingButSpaces() {
        #expect(Names.check(" ") == .badName && Names.check("\u{3000} ") == .badName && Names.check(" a") == nil)
        #expect(Names.check(" ", was: " ") == nil, "one that is there may stay")
    }
    @Test func aNoteThatCanNotBeWrittenLeavesNothing() throws {
        let b = Bench()
        b.folder.file("in/a", "a")
        _ = b.worker.perform(.rename(b.p("in/a"), to: "b"))
        b.worker.journal.beforeNote = { [journal = b.worker.journal] in journal.end() }
        #expect(b.worker.perform(.rename(b.p("in/b"), to: "c")).count == 0)
        b.worker.journal.beforeNote = nil
        #expect(b.worker.undo()?.count == 1 && b.folder.text("in/a") == "a")
    }
}

@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct SixthReviewedDiskTests {
    private let now = Int(Date().timeIntervalSince1970)

    /// The clock of a camera is some hours ahead.
    @Test func filesFromTheFutureMoveLikeOthers() {
        let b = Bench(), disk = SmallDisk(b, "MS-DOS FAT32", megabytes: 60)
        defer { disk.takeAway(force: true) }
        for i in 1...6 { b.folder.file("disk/DCIM/IMG_\(i).JPG", "picture \(i)", changed: now + (i > 3 ? 3 * 3600 : -3600)) }
        b.folder.file("disk/one", "one", changed: now + 86_400 * 300)
        b.folder.folder("out")
        let o = b.worker.perform(.move([b.p("disk/DCIM"), b.p("disk/one")], to: b.p("out")))
        #expect(o.problems == [] && o.count == 2 && b.tree("out/DCIM").count == 7 && access(b.p("disk/DCIM"), F_OK) != 0, "\(o)")
        #expect(b.worker.undo()?.problems == [] && b.tree("disk/DCIM").count == 7 && b.tree("out").count == 1)
    }
    /// A program still has a file open and writes into it after the crash.
    @Test(arguments: [true, false]) func whatIsWrittenAfterACrashIsKept(isUndo: Bool) {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway(force: true) }
        var written = 0
        for step in 5...200 {
            for old in ["in", "disk/out", "notes"] where access(b.p(old), F_OK) == 0 { b.folder.remove(old) }
            b.folder.folder("disk/out"); for i in 1...6 { b.folder.file("in/p/f\(i)", "\(i)") }
            // Undoing a copy takes the copy away; there the file is open in the copy.
            if isUndo { _ = Bench.worker(b.p("notes"), b.trash, b.path).perform(.copy([b.p("in/p")], to: b.p("disk/out"))) }
            let file = open(b.p(isUndo ? "disk/out/p/f6" : "in/p/f6"), O_WRONLY | O_APPEND)
            defer { close(file) }
            if CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", isUndo ? "undo" : "move", "replace", b.p("disk/out"), b.p("in/p")]) != nil { break }
            var s = stat()
            guard fstat(file, &s) == 0, s.st_nlink > 0 else { continue }
            write(file, "+two hours of work", 18)
            written += 1
            let worker = Bench.worker(b.p("notes"), b.trash, b.path)
            for _ in 1...2 { _ = worker.recover() }
            #expect(["in", "trash", "disk"].contains { b.tree($0).contains { $0.value.contains("two hours") } }, "step \(step): what was written later is gone")
            #expect(b.leftovers.isEmpty, "step \(step)")
        }
        #expect(written > (isUndo ? 3 : 10))
    }
    @Test func aStickThatNeverComesBackIsNotInTheWay() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        b.folder.file("in/old", "old"); b.folder.file("in/one", String(repeating: "x", count: 3_000_000))
        _ = b.worker.perform(.rename(b.p("in/old"), to: "new"))
        b.worker.hand.beforeChange = { if $0 == "write" { disk.takeAway(force: true) } }
        #expect(b.worker.perform(.copy([b.p("in/one")], to: disk.path)).problems.count == 1)
        b.worker.hand.beforeChange = nil
        let again = Bench.worker(b.p("notes"), b.trash, b.path)
        _ = again.recover()
        #expect(again.undo()?.count == 1 && b.folder.text("in/old") == "old")
        #expect(again.undo() == nil && again.redo()?.count == 1 && b.folder.text("in/new") == "old")
    }
}
