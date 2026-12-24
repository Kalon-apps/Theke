import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// What a fourth review found. Each of these failed before it was mended.
@Suite(.serialized) struct FourthReviewedTests {
    /// A program writes into the file that shall be replaced, without exchanging it.
    @Test(arguments: [true, false], ["question", "swap"]) func workSavedIntoTheOldOneStays(isCopy: Bool, moment: String) {
        let b = Bench(); b.folder.file("in/a.txt", "mine"); let old = b.folder.file("out/a.txt", "old")
        nonisolated(unsafe) var isDone = false
        @Sendable func save() { guard !isDone else { return }; isDone = true; let f = open(old, O_WRONLY | O_APPEND); write(f, "+new work", 9); close(f) }
        b.worker.hand.beforeChange = { if $0 == "swap", moment == "swap" { save() } }
        let paths = [b.p("in/a.txt")]
        let o = b.worker.perform(isCopy ? .copy(paths, to: b.p("out")) : .move(paths, to: b.p("out")), ask: { _ in if moment == "question" { save() }; return (.replace, false) })
        b.worker.hand.beforeChange = nil
        #expect(o.problems == [.init(name: "a.txt", trouble: .changedMeanwhile)])
        #expect(b.folder.text("out/a.txt") == "old+new work" && b.folder.text("in/a.txt") == "mine" && b.tree("trash").count == 1 && b.leftovers.isEmpty)
    }
    @Test func aLockedOneIsNotReplaced() {
        let b = Bench(); b.folder.file("in/a", "n"); let old = b.folder.file("out/a", "o"); chflags(old, UInt32(UF_IMMUTABLE)); defer { chflags(old, 0) }
        #expect(b.worker.perform(.copy([b.p("in/a")], to: b.p("out")), ask: { _ in (.replace, false) }).problems == [.init(name: "a", trouble: .oldLocked)])
    }
    @Test func longNamesOfOtherScripts() {
        let b = Bench(), name = String(repeating: "あ", count: 200)
        b.folder.file("in/a.txt", "x")
        #expect(b.worker.perform(.rename(b.p("in/a.txt"), to: name + ".txt")).problems.isEmpty)
        #expect(b.worker.perform(.copy([b.p("in/" + name + ".txt")], to: b.p("in"))).results == [b.p("in/" + name + " copy.txt")])
        #expect(b.worker.perform(.newFolder(in: b.p("in"), name: String(repeating: "あ", count: 256))).problems.first?.trouble == .tooLong)
    }
    @Test func aRefusedUndoIsSaidAgainAfterSomethingNew() {
        let b = Bench(); for n in ["a", "c"] { b.folder.file("in/" + n, n) }
        _ = b.worker.perform(.rename(b.p("in/a"), to: "a2"))
        _ = b.worker.perform(.newFile(in: b.p("in"), name: "new")); b.folder.file("in/new", "text")
        #expect(b.worker.undo()?.problems.count == 1)
        _ = b.worker.perform(.rename(b.p("in/c"), to: "c2"))
        #expect(b.worker.undo()?.problems == [])
        #expect(b.worker.undo()?.problems.count == 1 && b.folder.text("in/a2") == "a", "not silently the one before")
        #expect(b.worker.undo()?.problems == [] && b.folder.text("in/a") == "a")
    }
}

@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct FourthReviewedDiskTests {
    private func fresh(_ b: Bench) {
        for old in ["in", "trash", "disk/trash", "disk/o", "notes"] where access(b.p(old), F_OK) == 0 { b.folder.remove(old) }
        for new in ["trash", "disk/trash", "disk/o"] { b.folder.folder(new) }
    }
    /// Ended while the original is being removed; then the user renames the only whole one.
    @Test func aRenamedCopyAfterACrash() {
        let b = Bench(), disk = SmallDisk(b, "APFS", megabytes: 20); defer { disk.takeAway(force: true) }
        var seen: Set<Int> = []
        for step in 1...80 {
            fresh(b)
            for i in 1...6 { b.folder.file("in/dir/f\(i)", "\(i)") }
            if CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", "move", "replace", b.p("disk/o"), b.p("in/dir")]) != nil { break }
            guard access(b.p("disk/o/dir"), F_OK) == 0 else { continue }
            rename(b.p("disk/o/dir"), b.p("disk/o/My project"))
            let worker = Bench.worker(b.p("notes"), b.trash, b.path), found = worker.recover()
            let left = b.tree("in/dir").keys.filter { $0.hasPrefix("/f") }.count
            seen.insert(left)
            // Without an open note everything was over before.
            guard let one = found.first else { continue }
            // The original was gone and that was noted: the move is done.
            if left == 0, one.rests.isEmpty { continue }
            #expect((one.rests == [.init(path: b.p("in/dir"), copy: b.p("disk/o/My project"))]) == (left < 6), "step \(step), \(left) left: \(found)")
            #expect(b.leftovers.isEmpty)
            _ = worker.undo()
            #expect(b.tree("disk/o/My project").count == 7, "step \(step)")
        }
        #expect(seen.contains(3) && seen.contains(6), "\(seen)")
    }
    /// Ended during the second item. The user goes on working in the first, which is whole.
    @Test func workInAWholeCopyAfterACrash() {
        let b = Bench(), disk = SmallDisk(b, "APFS", megabytes: 20); defer { disk.takeAway(force: true) }
        var tried = 0
        for step in 1...80 {
            fresh(b)
            for n in ["one", "two"] { for i in 1...3 { b.folder.file("in/\(n)/f\(i)", "\(i)", changed: 1_600_000_000) } }
            if CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", "copy", "replace", b.p("disk/o"), b.p("in/one"), b.p("in/two")]) != nil { break }
            guard b.tree("disk/o/one").count == 4 else { continue }
            tried += 1
            // As if days had passed.
            b.folder.remove("disk/o/one/f1"); b.folder.file("disk/o/one/new chapter", "weeks of work", changed: 2_000_000_000)
            utimes(b.p("disk/o/one"), [timeval(tv_sec: 2_000_000_000, tv_usec: 0), timeval(tv_sec: 2_000_000_000, tv_usec: 0)])
            let isCut = tried % 2 == 0
            if isCut { truncate(b.p("disk/o/one/f2"), 0); utimes(b.p("disk/o/one/f2"), [timeval(tv_sec: 1_600_000_000, tv_usec: 0), timeval(tv_sec: 1_600_000_000, tv_usec: 0)]) }
            let found = Bench.worker(b.p("notes"), b.trash, b.path).recover()
            #expect(b.folder.text("disk/o/one/new chapter") == "weeks of work", "step \(step): \(found)")
            if let one = found.first { #expect(one.damaged.isEmpty && one.doubtful == (isCut ? ["one"] : []), "step \(step): \(found)") }
        }
        #expect(tried > 4)
    }
    @Test func lookingAtTheCopiesCanBeStoppedAndGoesOnLater() {
        let b = Bench(), disk = SmallDisk(b, "APFS", megabytes: 20); defer { disk.takeAway(force: true) }
        for step in (5...60).reversed() {
            fresh(b); b.folder.file("in/one", String(repeating: "x", count: 3_000_000)); b.folder.file("in/two", "2")
            guard CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", "copy", "-", b.p("disk/o"), b.p("in/one"), b.p("in/two")]) == nil, b.folder.text("disk/o/one") != nil else { continue }
            #expect(Bench.worker(b.p("notes"), b.trash, b.path).recover(goOn: { false }).isEmpty)
            #expect(Bench.worker(b.p("notes"), b.trash, b.path).recover().count == 1)
            return
        }
        Issue.record("never interrupted")
    }
    @Test(arguments: ["ExFAT", "MS-DOS FAT32"]) func namesOfMacOSOnOtherDisks(system: String) {
        let b = Bench(), disk = SmallDisk(b, system, megabytes: 60); defer { disk.takeAway(force: true) }
        let photo = b.folder.file("in/d/photo.jpg", "p"); setxattr(photo, "org.test.mark", "hello", 5, 0, 0)
        b.folder.file("in/d/._photo.jpg", "some bytes of another system")
        let start = b.tree("in"), o = b.worker.perform(.move([b.p("in/d")], to: disk.path))
        #expect(b.tree("in") == start && b.leftovers.isEmpty)
        #expect(o.problems.first?.trouble == .nameOfMarks && o.problems.first?.name.hasPrefix("d/") == true, "\(o.problems)")
    }
    @Test(arguments: ["delete", "move"]) func aDiskInsideIsSeenBefore(what: String) {
        let b = Bench(); for i in 1...4 { b.folder.file("in/proj/a\(i)", "x") }; b.folder.file("in/proj/z", "z"); b.folder.folder("in/proj/mnt")
        let other = SmallDisk(b, "APFS", megabytes: 20); defer { other.takeAway(force: true) }
        let c = Bench(), inner = SmallDisk(c, "APFS", megabytes: 20); inner.takeAway(force: true)
        let inside = SmallDisk(image: c.p("disk.dmg"), at: b.p("in/proj/mnt")); defer { inside.takeAway(force: true) }
        let o = b.worker.perform(what == "delete" ? .deleteForGood([b.p("in/proj")]) : .move([b.p("in/proj")], to: other.path))
        #expect(o.problems.map(\.trouble) == [.holdsDisk] && b.folder.text("in/proj/a1") == "x" && b.folder.text("in/proj/z") == "z", "\(o)")
    }
    /// The notes are on the full disk. One can still make room.
    @Test(arguments: ["trash", "delete"]) func aFullDiskCanBeCleared(what: String) {
        let b = Bench(), disk = SmallDisk(b, "APFS", megabytes: 60); defer { disk.takeAway(force: true) }
        let big = b.folder.file("disk/home/big", String(repeating: "7", count: 3_000_000))
        let worker = Bench.worker(disk.path + "/notes", b.trash, b.path)
        _ = worker.perform(.newFolder(in: disk.path + "/home", name: "x"))
        let f = open(disk.path + "/filler", O_CREAT | O_WRONLY, 0o644)
        for size in [1 << 16, 4096, 1] { let block = [UInt8](repeating: 1, count: size); while write(f, block, size) == size {} }
        fsync(f); close(f)
        let o = worker.perform(what == "trash" ? .trash([big]) : .deleteForGood([big]))
        #expect(o.problems == [] && access(big, F_OK) != 0, "\(o)")
    }
}
