import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// What the fifth reviewer of changing files found.
@Suite(.serialized) struct FifthReviewedTests {
    /// Two things in two folders, one of which can't be put back.
    private func bench() -> Bench {
        let b = Bench()
        b.folder.folder("out")
        b.folder.file("in/x/a", "a")
        b.folder.file("in/y/b", "b")
        return b
    }

    // MARK: Undo looks at everything first

    @Test func nothingIsUndoneWhenOneFolderIsGone() {
        let b = bench()
        _ = b.worker.perform(.trash([b.p("in/x/a"), b.p("in/y/b")]))
        b.folder.remove("in/x")
        let o = b.worker.undo()!
        #expect(o.count == 0 && o.problems.first?.name == "a" && o.problems.first?.trouble == .folderGone, "\(o)")
        #expect(b.tree("in").count == 2 && b.tree("trash").count == 3)
        // The folder is there again, and so is the way back.
        b.folder.folder("in/x")
        #expect(b.worker.undo()?.count == 2 && b.folder.text("in/x/a") == "a" && b.folder.text("in/y/b") == "b")
    }
    @Test func aFolderThatComesBackItselfIsNotMissed() {
        let b = bench(), start = b.tree("in")
        let o = b.worker.perform(.trash([b.p("in/x/a"), b.p("in/x")]))
        #expect(o.problems.isEmpty)
        #expect(b.worker.undo()?.problems.isEmpty == true && b.tree("in") == start)
    }
    @Test func nothingIsUndoneWhenOneFolderIsOnlyToRead() {
        let b = bench()
        _ = b.worker.perform(.move([b.p("in/x/a"), b.p("in/y/b")], to: b.p("out")))
        b.folder.mode("in/x", 0o555)
        defer { b.folder.mode("in/x", 0o755) }
        let o = b.worker.undo()!
        #expect(o.count == 0 && o.problems.first?.trouble == .noPermission && b.tree("out").count == 3, "\(o)")
    }
    @Test(arguments: ["copy", "move", "trash"]) func nothingIsUndoneWhenOneIsLocked(what: String) {
        let b = bench(), all = [b.p("in/x/a"), b.p("in/y/b")]
        _ = b.worker.perform(what == "copy" ? .copy(all, to: b.p("out")) : what == "move" ? .move(all, to: b.p("out")) : .trash(all))
        let locked = what == "trash" ? b.p("trash/a") : b.p("out/a"), before = b.tree("in")
        chflags(locked, UInt32(UF_IMMUTABLE))
        let o = b.worker.undo()!
        #expect(o.count == 0 && o.problems.first?.trouble == .locked && b.tree("in") == before, "\(o)")
        chflags(locked, 0)
        #expect(b.worker.undo()?.count == 2)
    }

    // MARK: The same for all

    @Test(arguments: [true, false]) func whatHasJustArrivedIsNotReplacedWithoutAsking(isCopy: Bool) {
        let b = Bench()
        for (n, text) in [("1", "one"), ("2", "two"), ("3", "three")] { b.folder.file("in/\(n)/x", text) }
        b.folder.file("out/x", "old")
        let all = ["1", "2", "3"].map { b.p("in/\($0)/x") }
        nonisolated(unsafe) var asked = 0
        let o = b.worker.perform(isCopy ? .copy(all, to: b.p("out")) : .move(all, to: b.p("out"))) { _ in
            asked += 1
            return asked == 1 ? (.replace, true) : (.keepBoth, true)
        }
        #expect(asked >= 2 && o.count == 3 && o.problems.isEmpty, "\(asked) \(o)")
        let texts = b.tree("out").filter { $0.key != "" }.map { $0.value.split(separator: " ")[1] }.sorted()
        #expect(texts == ["one", "three", "two"], "\(b.tree("out"))")
    }

    // MARK: Names

    /// Marks that join the "/" before them to one letter.
    @Test(arguments: ["\u{301}x", "\u{FE0F}x", "\u{200D}x"]) func namesThatBeginWithAnAccent(name: String) {
        let b = Bench()
        b.folder.folder("out")
        b.folder.folder("in/d")
        close(open(b.p("in/d/") + name, O_CREAT | O_WRONLY, 0o644))
        let start = b.tree("in"), it = b.p("in/d/") + name
        for change in [Change.copy([b.p("in/d")], to: b.p("out")), .copy([it], to: b.p("out")), .move([it], to: b.p("out")), .trash([it]), .rename(it, to: "z")] {
            let o = b.worker.perform(change), u = b.worker.undo()
            #expect(o.problems.isEmpty && u?.problems.isEmpty == true && b.tree("in") == start && b.tree("out") == ["": "folder"], "\(o)")
        }
    }
}

@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct FifthReviewedDiskTests {
    @Test func whatIsWrittenWhileTheOriginalGoesIsKept() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway(force: true) }
        for i in 1...5 { b.folder.file("in/d/f\(i)", "\(i)") }
        let file = open(b.p("in/d/f5"), O_WRONLY | O_APPEND)
        defer { close(file) }
        nonisolated(unsafe) var n = 0
        b.worker.hand.beforeChange = { what in if what == "remove" { n += 1; if n == 2 { write(file, "+late", 5) } } }
        let o = b.worker.perform(.move([b.p("in/d")], to: disk.path))
        b.worker.hand.beforeChange = nil
        #expect(b.folder.text("in/d/f5") == "5+late", "\(o) \(b.tree("in"))")
        #expect(!o.problems.isEmpty && b.leftovers.isEmpty, "\(o)")
        #expect((1...5).allSatisfy { b.folder.text("disk/d/f\($0)") == "\($0)" })
    }

    /// The power went after an old file was replaced by a copy that did not get to the disk.
    @Test(arguments: [true, false]) func whatADamagedCopyReplacedComesBack(isTrashOpen: Bool) {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway(force: true) }
        b.folder.file("in/one", String(repeating: "x", count: 5000))
        var seen = 0, undone = 0
        for step in 5...60 {
            for old in ["disk/out", "disk/trash", "notes"] where access(b.p(old), F_OK) == 0 { b.folder.remove(old) }
            b.folder.folder("disk/trash")
            b.folder.file("disk/out/one", "years of work")
            if CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", "copy", "replace", b.p("disk/out"), b.p("in/one")]) != nil { break }
            guard b.folder.text("disk/out/one")?.count == 5000 else { continue }
            var s = stat()
            stat(b.p("disk/out/one"), &s)
            truncate(b.p("disk/out/one"), 100)
            utimensat(AT_FDCWD, b.p("disk/out/one"), [s.st_atimespec, s.st_mtimespec], 0)
            if !isTrashOpen { b.folder.mode("disk/trash", 0o300) }
            let worker = Bench.worker(b.p("notes"), b.trash, b.path), found = worker.recover()
            if !isTrashOpen { b.folder.mode("disk/trash", 0o755) }
            guard found.first?.damaged == ["one"] else { continue }
            seen += 1
            if isTrashOpen {
                #expect(b.folder.text("disk/out/one") == "years of work" && found.first?.replaced == [.init(name: "one", isBack: true)], "step \(step): \(found)")
                #expect(worker.undo() == nil, "nothing is left to undo")
            } else {
                #expect(found.first?.replaced == [.init(name: "one", isBack: false)] && b.folder.text("disk/out/one") == nil, "step \(step): \(found)")
                // Later the Trash may be opened: then undo puts it back, if it is known which one it is.
                let o = worker.undo()
                if o?.problems.isEmpty == true { undone += 1; #expect(b.folder.text("disk/out/one") == "years of work", "step \(step)") }
                #expect(b.tree("disk").values.contains { $0.contains("years of work") }, "step \(step): \(String(describing: o))")
            }
        }
        #expect(seen > 0 && (isTrashOpen || undone > 0))
    }
}
