import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// What a review found. Each of these failed before it was mended.
@Suite(.serialized) struct ReviewedTests {
    let b = Bench()
    init() { b.folder.folder("in"); b.folder.folder("out") }

    /// Another program saves a file as most of them do: a new file that takes the name.
    static func save(_ b: Bench, _ name: String) { b.folder.file(name + ".next", "SAVED LATER"); rename(b.p(name + ".next"), b.p(name)) }

    @Test(arguments: [true, false]) func savedWhileTheQuestionWaits(isCopy: Bool) {
        b.folder.file("in/a.txt", "incoming"); b.folder.file("out/a.txt", "old")
        let o = b.worker.perform(isCopy ? .copy([b.p("in/a.txt")], to: b.p("out")) : .move([b.p("in/a.txt")], to: b.p("out")), ask: { [b] _ in
            ReviewedTests.save(b, "out/a.txt")
            return (.replace, false)
        })
        #expect(o.problems == [.init(name: "a.txt", trouble: .changedMeanwhile)])
        #expect(b.folder.text("in/a.txt") == "incoming" && b.folder.text("out/a.txt") == "SAVED LATER" && b.leftovers.isEmpty)
    }
    /// At every moment of a replacing copy or move, on either side: what was saved is never out of sight.
    static func saveAtEveryStep(_ goal: String, _ make: () -> Bench) {
        for isCopy in [true, false] { for name in ["in/a.txt", goal + "/a.txt"] {
            for step in 1...60 {
                let b = make()
                b.folder.file("in/a.txt", "incoming"); b.folder.file(goal + "/a.txt", "old")
                nonisolated(unsafe) var n = 0, swaps = 0
                // Once it is in its place, saving over it is what anyone may do.
                b.worker.hand.beforeChange = { what in if n < step, what == "swap" { swaps += 1 }; n += 1; if n == step { save(b, name) } }
                let o = b.worker.perform(isCopy ? .copy([b.p("in/a.txt")], to: b.p(goal)) : .move([b.p("in/a.txt")], to: b.p(goal)), ask: { _ in (.replace, false) })
                b.worker.hand.beforeChange = nil
                let place = "copy \(isCopy), \(name), step \(step): \(o)"
                let seen = ["in", goal, "trash", "disk/trash"].flatMap { b.tree($0).values }.joined(separator: "\n")
                #expect(b.leftovers.isEmpty, "\(place): \(b.leftovers)")
                if n >= step { #expect(seen.contains("SAVED LATER"), "\(place)") }
                #expect(seen.contains("old") || name != "in/a.txt", "\(place)")
                #expect(seen.contains("incoming") || name == "in/a.txt" || swaps == 2 && !isCopy, "\(place)")
                if n < step { break }
            }
        } }
    }
    @Test func savedAtEveryStep() { ReviewedTests.saveAtEveryStep("out") { let b = Bench(); b.folder.folder("in"); b.folder.folder("out"); return b } }

    /// Saved anew before the swap, so the replacing is taken back; and just before that someone writes into the copy that stands there.
    @Test(arguments: [true, false]) func writtenIntoTheCopyBeforeItIsTakenBack(isFolder: Bool) {
        let inside = isFolder ? "a/x" : "a"
        b.folder.file("in/" + inside, "incoming"); b.folder.file("out/" + inside, "old")
        nonisolated(unsafe) var swaps = 0
        b.worker.hand.beforeChange = { [b] what in
            guard what == "swap" else { return }
            swaps += 1
            if swaps == 1 {
                if isFolder { b.folder.file("next/x", "SAVED LATER"); rename(b.p("out/a"), b.p("aside")); rename(b.p("next"), b.p("out/a")) } else { ReviewedTests.save(b, "out/a") }
            } else if b.folder.text("out/" + inside) == "incoming" { let f = open(b.p("out/" + inside), O_WRONLY | O_TRUNC); write(f, "WRITTEN", 7); close(f) }
        }
        let o = b.worker.perform(.copy([b.p("in/a")], to: b.p("out")), ask: { _ in (.replace, false) })
        b.worker.hand.beforeChange = nil
        #expect(o.problems == [.init(name: "a", trouble: .changedMeanwhile)])
        let seen = b.tree("out").values.joined(separator: "\n")
        #expect(seen.contains("SAVED LATER") && seen.contains("WRITTEN") && b.leftovers.isEmpty, "\(b.tree("out")) \(b.leftovers)")
    }

    @Test func aRefusedUndoDoesNotBlockTheOnesBefore() {
        b.folder.file("in/a", "a"); b.folder.file("in/b", "b")
        _ = b.worker.perform(.rename(b.p("in/a"), to: "z"))
        _ = b.worker.perform(.copy([b.p("in/b")], to: b.p("out")))
        b.folder.file("out/b", "edited")
        #expect(b.worker.undo()?.problems == [.init(name: "b", trouble: .changedSince)])
        #expect(b.worker.undo()?.problems == [] && b.folder.text("in/a") == "a" && b.folder.text("out/b") == "edited")
        // The last one is tried again: perhaps it is possible now.
        #expect(b.worker.undo()?.problems == [.init(name: "b", trouble: .changedSince)])
        b.folder.remove("out/b"); link(b.p("in/b"), b.p("out/b"))
        #expect(b.worker.undo()?.problems == [])
    }
    @Test func whatWasDeletedForGoodIsSaid() {
        b.folder.file("in/a", "a"); b.folder.file("in/b", "b")
        _ = b.worker.perform(.rename(b.p("in/a"), to: "z"))
        _ = b.worker.perform(.deleteForGood([b.p("in/b")]))
        #expect(b.worker.undo()?.problems == [.init(name: "b", trouble: .gone)] && b.folder.text("in/z") == "a")
        #expect(b.worker.undo()?.problems == [] && b.folder.text("in/a") == "a")
    }
    @Test func aStoppedUndoCanGoOn() {
        for n in 1...5 { b.folder.file("in/n\(n)", "x") }
        let start = b.tree("in")
        _ = b.worker.perform(.move((1...5).map { b.p("in/n\($0)") }, to: b.p("out")))
        let done = b.tree("out")
        var left = 3
        let o = b.worker.undo(goOn: { left -= 1; return left > 0 })
        #expect(o?.isStopped == true && o?.count == 2 && b.tree("in").count == 3)
        let again = Bench.worker(b.p("notes"), b.trash, b.path)
        #expect(again.undo()?.count == 3 && b.tree("in") == start && !again.canUndo)
        while let o = again.redo() { #expect(o.problems == []) }
        #expect(b.tree("out") == done && b.tree("in").count == 1)
        while let o = again.undo() { #expect(o.problems == []) }
        #expect(b.tree("in") == start)
    }
    @Test func aStoppedRedoCanGoOn() {
        for n in 1...5 { b.folder.file("in/n\(n)", "x") }
        let start = b.tree("in")
        _ = b.worker.perform(.move((1...5).map { b.p("in/n\($0)") }, to: b.p("out")))
        let done = b.tree("out")
        _ = b.worker.undo()
        var left = 3
        #expect(b.worker.redo(goOn: { left -= 1; return left > 0 })?.count == 2)
        #expect(b.worker.redo()?.count == 3 && b.tree("out") == done && !b.worker.canRedo)
        while let o = b.worker.undo() { #expect(o.problems == []) }
        #expect(b.tree("in") == start)
    }
    /// Turned back in the middle: the next undo tries the same again.
    @Test func aFailedUndoStays() {
        b.folder.file("in/first", "1"); b.folder.file("in/x", "new"); b.folder.file("out/x", "old")
        _ = b.worker.perform(.rename(b.p("in/first"), to: "second"))
        let start = (b.tree("in"), b.tree("out"))
        _ = b.worker.perform(.move([b.p("in/x")], to: b.p("out")), ask: { _ in (.replace, false) })
        let done = (b.tree("in"), b.tree("out"))
        nonisolated(unsafe) var n = 0
        b.worker.hand.beforeChange = { [b] _ in n += 1; if n == 3 { b.folder.mode("trash", 0o555) } }
        #expect(b.worker.undo()?.problems.isEmpty == false)
        b.worker.hand.beforeChange = nil
        b.folder.mode("trash", 0o755)
        #expect(b.tree("in") == done.0 && b.tree("out") == done.1 && b.leftovers.isEmpty)
        let again = Bench.worker(b.p("notes"), b.trash, b.path)
        #expect(again.undo()?.problems == [] && b.tree("in") == start.0 && b.tree("out") == start.1)
    }

    @Test func aFolderThatCanOnlyBeRead() {
        b.folder.file("in/mod/deep/x", "x"); b.folder.mode("in/mod/deep", 0o555); b.folder.mode("in/mod", 0o555)
        defer { for x in ["in/mod", "in/mod/deep", "out/mod", "out/mod/deep"] { chmod(b.p(x), 0o755) } }
        func mode(_ name: String) -> mode_t { var s = stat(); return stat(b.p(name), &s) == 0 ? s.st_mode & 0o777 : 0 }
        #expect(b.worker.perform(.copy([b.p("in/mod")], to: b.p("out"))).problems == [])
        #expect(b.folder.text("out/mod/deep/x") == "x" && mode("out/mod") == 0o555 && mode("out/mod/deep") == 0o555 && mode("in/mod") == 0o555)
        #expect(b.worker.undo()?.problems == [] && !FileManager.default.fileExists(atPath: b.p("out/mod")))
        #expect(b.worker.perform(.move([b.p("in/mod")], to: b.p("out"))).problems == [] && mode("out/mod") == 0o555)
        #expect(b.worker.perform(.deleteForGood([b.p("out/mod")])).problems == [] && b.tree("out").count == 1 && b.leftovers.isEmpty)
    }
    /// The rest of what is being deleted comes back.
    @Test func deletingShowsHowFarItIsAndCanBeStopped() {
        for n in 1...3000 { b.folder.file("in/big/\(n)", "") }
        nonisolated(unsafe) var told = 0, asked = 0
        let o = b.worker.perform(.deleteForGood([b.p("in/big")]), goOn: { asked += 1; return asked < 1500 }, tell: { told += 1; #expect($0.part.map { $0 >= 0 && $0 <= 1 } ?? true) })
        let rest = b.tree("in/big").count - 1
        #expect(o.isStopped && o.problems == [] && rest > 0 && rest < 3000 && b.leftovers.isEmpty, "\(o), \(rest) left")
        #expect(b.worker.perform(.deleteForGood([b.p("in/big")])).problems == [] && b.tree("in").count == 1)
    }

    @Test(arguments: ["trash", "move", "delete"]) func aFolderAndSomethingInIt(what: String) {
        b.folder.file("in/dir/deep/x", "x"); b.folder.file("in/dir2", "y")
        let paths = [b.p("in/dir/deep/x"), b.p("in/dir"), b.p("in/dir2")]
        let o = b.worker.perform(what == "trash" ? .trash(paths) : what == "move" ? .move(paths, to: b.p("out")) : .deleteForGood(paths))
        #expect(o.problems == [] && o.count == 2 && b.tree("in").count == 1, "\(o)")
    }
    @Test func deepFolders() {
        #expect(Worker.manyFiles() >= 4096)
    }
}

@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct ReviewedDiskTests {
    @Test func savedAtEveryStepOnAnotherDisk() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway() }
        ReviewedTests.saveAtEveryStep("disk/out") {
            for old in ["in", "disk/out", "trash", "disk/trash", "notes"] where access(b.p(old), F_OK) == 0 { b.folder.remove(old) }
            for new in ["in", "disk/out", "trash", "disk/trash"] { b.folder.folder(new) }
            return b
        }
    }
    /// exFAT gives an empty file another number each time.
    @Test(arguments: ["ExFAT", "MS-DOS FAT32"]) func emptyFiles(kind: String) {
        let b = Bench(), disk = SmallDisk(b, kind)
        defer { disk.takeAway() }
        b.folder.folder("disk/trash"); b.folder.folder("disk/to"); b.folder.file("disk/a", "")
        let start = b.tree("disk")
        #expect(b.worker.perform(.rename(b.p("disk/a"), to: "b")).problems == [])
        #expect(b.worker.perform(.move([b.p("disk/b")], to: b.p("disk/to"))).problems == [])
        #expect(b.worker.perform(.trash([b.p("disk/to/b")])).problems == [])
        for _ in 1...3 { let o = b.worker.undo(); #expect(o?.problems == [] && o?.count == 1, "\(String(describing: o))") }
        #expect(b.tree("disk").keys.sorted() == start.keys.sorted())
    }
    /// The power goes while a copy is still in the memory of the disk: the file is there, but not all that was in it.
    @Test func aCopyCutShortIsFound() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway() }
        b.folder.folder("disk/trash"); b.folder.folder("disk/out"); b.folder.file("in/good", "good"); b.folder.file("in/one", String(repeating: "x", count: 5000))
        var wasCut = false
        for step in 5...60 {
            for old in ["disk/out", "disk/trash", "notes"] where access(b.p(old), F_OK) == 0 { b.folder.remove(old) }
            b.folder.folder("disk/trash"); b.folder.folder("disk/out")
            let ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", "copy", "-", b.p("disk/out"), b.p("in/one"), b.p("in/good")])
            if ended != nil { break }
            guard let old = b.folder.text("disk/out/one") else { continue }
            #expect(old.count == 5000)
            wasCut = true
            var s = stat(); stat(b.p("disk/out/one"), &s)
            truncate(b.p("disk/out/one"), 100)
            utimensat(AT_FDCWD, b.p("disk/out/one"), [s.st_atimespec, s.st_mtimespec], 0)
            let found = Bench.worker(b.p("notes"), b.trash, b.path).recover()
            #expect(found.first?.damaged == ["one"], "step \(step): \(found)")
            #expect(b.folder.text("disk/out/one") == nil && b.folder.text("in/one")?.count == 5000 && b.leftovers.isEmpty)
        }
        #expect(wasCut)
    }
    /// A file with holes takes no more room than it did.
    @Test func holesStayHoles() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway() }
        let f = open(b.folder.file("in/image", "start"), O_WRONLY); ftruncate(f, 300_000_000); pwrite(f, "end", 3, 299_999_997); close(f)
        #expect(b.worker.perform(.copy([b.p("in/image")], to: disk.path)).problems == [])
        var s = stat(); stat(disk.path + "/image", &s)
        #expect(s.st_size == 300_000_000 && s.st_blocks * 512 < 20_000_000, "\(s.st_blocks * 512)")
        #expect(b.worker.perform(.move([b.p("in/image")], to: disk.path), ask: { _ in (.replace, false) }).problems == [], "compared, and the same")
    }
}
