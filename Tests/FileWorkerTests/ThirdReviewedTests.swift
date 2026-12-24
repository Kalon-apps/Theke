import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// What a third review found. Each of these failed before it was mended.
@Suite(.serialized) struct ThirdReviewedTests {
    @Test func whatIsSaidAfterACrashIsTrue() {
        for step in 1...30 {
            let b = Bench()
            b.folder.file("in/a.txt", "a"); b.folder.file("in/old", "old"); b.folder.folder("out")
            _ = b.worker.perform(.rename(b.p("in/old"), to: "newname"))
            if CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", "copy", "replace", b.p("out"), b.p("in/a.txt")]) != nil { break }
            let again = Bench.worker(b.p("notes"), b.trash, b.path)
            guard let found = again.recover().first else { continue }
            #expect(found.isNothing == (b.folder.text("out/a.txt") == nil), "step \(step): \(found)")
        }
    }
    @Test func replaceForAllFilesDoesNotTakeAFolder() {
        let b = Bench(); b.folder.file("in/a", "a"); b.folder.file("in/b", "b"); b.folder.file("in/notes", "just a file")
        b.folder.file("out/a", "o"); b.folder.file("out/b", "o"); b.folder.file("out/notes/1", "precious")
        var asked: [String] = []
        _ = b.worker.perform(.copy(["a", "b", "notes"].map { b.p("in/" + $0) }, to: b.p("out")), ask: { c in
            asked.append(Worker.name(c.target))
            return (Worker.name(c.target) == "notes" ? .skip : .replace, true)
        })
        #expect(asked == ["a", "notes"] && b.folder.text("out/notes/1") == "precious" && b.folder.text("out/b") == "b")
    }
    @Test func theOneThatFailsIsNamed() {
        let b = Bench(); b.folder.file("in/Project/src/deep/secret.key", "k"); b.folder.file("in/Project/a", "a"); b.folder.folder("out")
        let secret = "in/Project/src/deep/secret.key"
        b.folder.mode(secret, 0)
        #expect(b.worker.perform(.copy([b.p("in/Project")], to: b.p("out"))).problems == [.init(name: "Project/src/deep/secret.key", trouble: .noPermission)])
        b.folder.mode(secret, 0o644)
        chflags(b.p(secret), UInt32(UF_IMMUTABLE))
        #expect(b.worker.perform(.deleteForGood([b.p("in/Project")])).problems == [.init(name: "Project/src/deep/secret.key", trouble: .locked)])
        chflags(b.p(secret), 0)
        // The next one that fails by itself is not blamed on the last.
        #expect(b.worker.perform(.copy([b.p("in/none")], to: b.p("out"))).problems == [.init(name: "none", trouble: .notThere)])
    }
    @Test func mergingAnEmptyFolderIsSomething() {
        let b = Bench(); b.folder.folder("in/dir"); b.folder.file("out/dir/x", "x")
        let o = b.worker.perform(.move([b.p("in/dir")], to: b.p("out")), ask: { _ in (.merge, false) })
        #expect(o.count == 1 && access(b.p("in/dir"), F_OK) != 0, "\(o)")
        #expect(b.worker.undo()?.count == 1 && access(b.p("in/dir"), F_OK) == 0)
    }
    @Test func mergeIsAskedOnce() {
        let b = Bench(); b.folder.file("in/d/d1/d2/x", "new"); b.folder.file("in/d/e1/y", "y"); b.folder.file("out/d/d1/d2/x", "old"); b.folder.file("out/d/e1/z", "z")
        var asked: [String] = []
        _ = b.worker.perform(.copy([b.p("in/d")], to: b.p("out")), ask: { c in asked.append(Worker.name(c.target)); return (c.canMerge ? .merge : .skip, false) })
        #expect(asked == ["d", "x"] && b.folder.text("out/d/d1/d2/x") == "old" && b.folder.text("out/d/e1/y") == "y")
    }
    @Test func notesOfTheFinderDoNotKeepTheWorkingFolder() {
        let b = Bench(); b.folder.file("in/a.txt", "a"); b.folder.folder("out")
        nonisolated(unsafe) var isDone = false
        let out = b.p("out")
        b.worker.hand.beforeChange = { w in
            if w == "rename", !isDone, let hidden = (try? FileManager.default.contentsOfDirectory(atPath: out))?.first(where: { $0.hasPrefix(".test-") }) { isDone = true; close(open(out + "/" + hidden + "/.DS_Store", O_CREAT | O_WRONLY, 0o644)) }
        }
        _ = b.worker.perform(.copy([b.p("in/a.txt")], to: out)); b.worker.hand.beforeChange = nil
        #expect(isDone && b.leftovers.isEmpty && b.folder.text("out/a.txt") == "a")
    }
    @Test func undoShowsHowFarItIs() {
        let b = Bench(); b.folder.folder("out")
        for i in 0..<600 { b.folder.file("in/f\(i)") }
        _ = b.worker.perform(.copy((0..<600).map { b.p("in/f\($0)") }, to: b.p("out")))
        var parts: [Double] = []
        #expect(b.worker.undo(tell: { p in if let part = p.part { parts.append(part) } })?.count == 600)
        #expect(parts.count > 1 && parts == parts.sorted() && parts.last! <= 1, "\(parts)")
    }
}

@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct ThirdReviewedDiskTests {
    /// People pull out a stick exactly when the copy looks done.
    @Test func aStickPulledOutAtAnyStepLeavesTheOriginal() {
        for step in 1...60 {
            let b = Bench(); b.folder.file("in/thesis.txt", "years of work")
            let disk = SmallDisk(b, "APFS", megabytes: 20)
            defer { disk.takeAway(force: true) }
            mkdir(disk.path + "/o", 0o755)
            nonisolated(unsafe) var n = 0, at = ""
            b.worker.hand.beforeChange = { what in n += 1; if n == step { at = what; disk.takeAway(force: true) } }
            let o = b.worker.perform(.move([b.p("in/thesis.txt")], to: disk.path + "/o"))
            b.worker.hand.beforeChange = nil
            if n < step { #expect(o.count == 1 && step > 5); break }
            // Only when the copy was written out and compared may the original be gone, and then it was said to be done.
            let isGoing = at == "remove"
            #expect(b.folder.text("in/thesis.txt") == "years of work" || isGoing, "step \(step), \(at): \(b.tree("in")) \(o)")
            #expect(b.tree("in").keys.allSatisfy { !$0.contains(".test-") }, "step \(step), \(at): \(b.tree("in"))")
            if o.count == 0, !isGoing { #expect(o.problems.first?.trouble == .diskGone, "step \(step), \(at): \(o)") }
        }
    }
    @Test func afterACrashWithoutTheDiskTheOriginalComesBack() {
        for step in 1...60 {
            let b = Bench(); b.folder.file("in/thesis.txt", "years of work")
            let image = b.p("disk.dmg")
            var disk = SmallDisk(b, "APFS", megabytes: 20)
            defer { disk.takeAway(force: true) }
            mkdir(disk.path + "/o", 0o755)
            let ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", "move", "replace", disk.path + "/o", b.p("in/thesis.txt")])
            if ended != nil { break }
            disk.takeAway(force: true)
            let found = Bench.worker(b.p("notes"), b.trash, b.path).recover()
            let isHidden = b.folder.text("in/thesis.txt") == nil && b.tree("in").values.contains { $0.contains("years of work") }
            #expect((found.first?.waiting != nil) == isHidden, "step \(step): \(b.tree("in")) \(found)")
            disk = SmallDisk(image: image, at: b.p("disk"))
            let again = Bench.worker(b.p("notes"), b.trash, b.path)
            _ = again.recover()
            let isOnDisk = (try? String(contentsOfFile: disk.path + "/o/thesis.txt", encoding: .utf8)) == "years of work"
            #expect((isOnDisk || b.folder.text("in/thesis.txt") == "years of work") && b.leftovers.isEmpty, "step \(step): \(b.tree("in")) \(b.leftovers)")
            #expect(again.undo()?.problems.isEmpty != false && b.folder.text("in/thesis.txt") == "years of work", "step \(step)")
        }
    }
    @Test func whatIsWrittenDuringTheLastFlushIsKept() {
        let b = Bench(); b.folder.file("in/log.txt", "first\n")
        let disk = SmallDisk(b, "APFS", megabytes: 20); defer { disk.takeAway(force: true) }
        mkdir(disk.path + "/o", 0o755)
        let f = open(b.p("in/log.txt"), O_WRONLY | O_APPEND); defer { close(f) }
        nonisolated(unsafe) var isDone = false
        b.worker.hand.beforeChange = { w in if w == "write out", !isDone { isDone = true; write(f, "second\n", 7) } }
        let o = b.worker.perform(.move([b.p("in/log.txt")], to: disk.path + "/o"))
        b.worker.hand.beforeChange = nil
        #expect(isDone && b.folder.text("in/log.txt") == "first\nsecond\n" && o.problems.first?.trouble == .originalStays)
    }
    /// The original can be removed only in part, and the program ends at any step on that way. Undo never puts the only whole one away.
    @Test func aRestThatStaysAndACrash() {
        let keeper = Bench(), disk = SmallDisk(keeper, "APFS", megabytes: 20); defer { disk.takeAway(force: true) }
        for step in 1...200 {
            for old in ["in", "trash", "disk/trash", "disk/o", "notes"] where access(keeper.p(old), F_OK) == 0 { keeper.folder.remove(old) }
            for new in ["trash", "disk/trash", "disk/o"] { keeper.folder.folder(new) }
            for name in (1...12).map({ "f\($0)" }) + ["shut/keep"] { keeper.folder.file("in/dir/" + name, name) }
            let whole = keeper.tree("in/dir").count
            SecondReviewedTests.hideProtected(keeper.p("in/dir/shut"), true)
            defer { for place in ["in", "trash", "disk/trash", "disk/o"] { for path in keeper.tree(place).keys where path.hasSuffix("/shut") { SecondReviewedTests.hideProtected(keeper.p(place + path), false) } } }
            let ended = CrashTests.run([keeper.path, keeper.p("notes"), keeper.p("trash"), "\(step)", "move", "replace", keeper.p("disk/o"), keeper.p("in/dir")])
            let again = Bench.worker(keeper.p("notes"), keeper.trash, keeper.path)
            _ = again.recover()
            #expect(keeper.leftovers.isEmpty, "step \(step): \(keeper.leftovers)")
            let said = again.undo()
            #expect(keeper.tree("in/dir").count == whole || keeper.tree("disk/o/dir").count == whole, "step \(step): \(String(describing: said)) \(keeper.tree("in")) \(keeper.tree("disk/o"))")
            if ended != nil { #expect(step > 20); return }
        }
        Issue.record("it never came to an end")
    }
}
