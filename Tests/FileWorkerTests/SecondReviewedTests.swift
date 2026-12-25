import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// What a second review found. Each of these failed before it was mended.
@Suite(.serialized) struct SecondReviewedTests {
    /// The folder is renamed by another program before each single step, and the program goes on or ends there.
    static func renamedAtEveryStep(_ goal: String, kill: Bool, _ make: () -> Bench) {
        for isCopy in [true, false] { for isReplaced in [true, false] { for renamed in [goal, "in"] {
            for step in 1...60 {
                let b = make(), better = (renamed as NSString).deletingLastPathComponent + "/better"
                b.folder.file("in/a.txt", "incoming")
                if isReplaced { b.folder.file(goal + "/a.txt", "old") } else { b.folder.folder(goal) }
                let place = "copy \(isCopy), replaced \(isReplaced), \(renamed) renamed at step \(step), killed \(kill)"
                var isOver = false, o: Outcome?
                if kill {
                    isOver = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", isCopy ? "copy" : "move", "replace", b.p(goal), b.p("in/a.txt")]) != nil
                    rename(b.p(renamed), b.p(better))
                } else {
                    nonisolated(unsafe) var n = 0
                    b.worker.hand.beforeChange = { _ in n += 1; if n == step { rename(b.p(renamed), b.p(better)) } }
                    o = b.worker.perform(isCopy ? .copy([b.p("in/a.txt")], to: b.p(goal)) : .move([b.p("in/a.txt")], to: b.p(goal)), ask: { _ in (.replace, false) })
                    b.worker.hand.beforeChange = nil
                    isOver = n < step
                }
                if kill { _ = Bench.worker(b.p("notes"), b.trash, b.path).recover() }
                let seen = ["in", goal, "trash", "disk/trash"].map { b.tree($0 == renamed && access(b.p(better), F_OK) == 0 ? better : $0).values.joined(separator: "\n") }
                #expect(b.leftovers.isEmpty, "\(place): \(b.leftovers)")
                #expect(seen.joined().contains("incoming"), "\(place)")
                if isReplaced { #expect(seen.joined().contains("old"), "\(place)") }
                // What is said is what happened.
                if let o { #expect((o.count == 1) == (seen[1].contains("incoming") && (isCopy || !seen[0].contains("incoming"))), "\(place): \(o)") }
                if isOver { break }
            }
        } } }
    }
    @Test(arguments: [true, false]) func aFolderIsRenamedOnTheWay(kill: Bool) { SecondReviewedTests.renamedAtEveryStep("out", kill: kill) { Bench() } }

    /// Nothing in it can be deleted that has this mark.
    static func protect(_ path: String, _ on: Bool, _ word: String = "delete") {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/chmod")
        p.arguments = on ? ["+a", "everyone deny " + word, path] : ["-N", path]
        try! p.run(); p.waitUntilExit()
    }

    /// A folder that can only be read, and says that nothing may be deleted from it: only the removal itself finds out. Anything else is seen before.
    static func hideProtected(_ path: String, _ on: Bool) {
        chmod(path, 0o755); protect(path, on, "delete_child"); if on { chmod(path, 0o555) }
    }
    @Test func aDeletionThatEndsHalfwaySaysSo() {
        let b = Bench()
        for name in (1...30).map({ "f\($0)" }) + ["shut/keep"] { b.folder.file("in/dir/" + name, name) }
        SecondReviewedTests.hideProtected(b.p("in/dir/shut"), true)
        defer { SecondReviewedTests.hideProtected(b.p("in/dir/shut"), false) }
        let o = b.worker.perform(.deleteForGood([b.p("in/dir")]))
        #expect(b.folder.text("in/dir/shut/keep") == "shut/keep" && b.tree("in/dir").count < 33 && b.leftovers.isEmpty)
        #expect(o.problems == [.init(name: "dir", trouble: .partDeleted)] && o.count == 0)
        #expect(b.worker.undo()?.problems.first?.trouble == .gone)
    }
    @Test func aDeletionThatCouldNotBeginSaysThat() {
        let b = Bench()
        b.folder.file("in/keep", "keep")
        SecondReviewedTests.protect(b.p("in/keep"), true)
        defer { SecondReviewedTests.protect(b.p("in/keep"), false) }
        #expect(b.worker.perform(.deleteForGood([b.p("in/keep")])).problems == [.init(name: "keep", trouble: .protected)])
        #expect(b.folder.text("in/keep") == "keep" && b.leftovers.isEmpty && !b.worker.canUndo)
    }

    /// Without a Trash the copy is deleted for good when it is undone. What someone saves into it at any moment stays.
    @Test func savedWhileACopyIsUndoneWithoutATrash() {
        for step in 1...60 {
            let b = Bench()
            b.folder.file("in/dir/a.txt", "a"); b.folder.file("in/dir/b.txt", "b"); b.folder.folder("out")
            _ = b.worker.perform(.copy([b.p("in/dir")], to: b.p("out")))
            b.trash.trouble = .noTrash
            nonisolated(unsafe) var n = 0, isSaved = false
            b.worker.hand.beforeChange = { _ in n += 1; if n == step, access(b.p("out/dir"), F_OK) == 0 { isSaved = true; b.folder.file("out/dir/a.txt", "SAVED LATER") } }
            let o = b.worker.undo()
            b.worker.hand.beforeChange = nil
            if isSaved { #expect(b.folder.text("out/dir/a.txt") == "SAVED LATER" && o?.count == 0, "step \(step): \(String(describing: o))") }
            #expect(b.leftovers.isEmpty)
            if n < step { #expect(step > 3 && b.tree("out") == ["": "folder"]); break }
        }
    }

    @Test func undoOfManyBeginsAtOnce() {
        let b = Bench(), count = 6000
        b.folder.folder("out")
        for n in 0..<count { b.folder.file("in/f\(n)", "") }
        _ = b.worker.perform(.move((0..<count).map { b.p("in/f\($0)") }, to: b.p("out")))
        nonisolated(unsafe) var first: UInt64?
        let start = DispatchTime.now().uptimeNanoseconds
        b.worker.hand.beforeChange = { _ in if first == nil { first = DispatchTime.now().uptimeNanoseconds } }
        var told = 0
        let o = b.worker.undo(goOn: { told < 3 }, tell: { _ in told += 1 })
        #expect(first.map { ($0 - start) / 1_000_000 } ?? .max < 4000, "a second when the Mac has nothing else to do")
        #expect(told == 3 && o?.isStopped == true, "it tells how far it is, and can be stopped")
        #expect(b.worker.undo()?.problems == [] && b.tree("in").count == count + 1)
    }

    @Test func aFileMissingInTheCopyIsFound() throws {
        let b = Bench()
        b.folder.file("in/dir/a", "a", changed: 1000); b.folder.file("in/dir/b", "b"); b.folder.file("out/dir/a", "a", changed: 1000)
        let now = Int64(Date().timeIntervalSince1970 * 1e9) + 1_000_000_000
        func look(_ at: Int64) throws -> Bool { try b.worker.hand.isCutShort(try Folder(b.p("out")), "dir", try Folder(b.p("in")), "dir", at: at).isCut }
        #expect(try look(now))
        #expect(try !look(now - 3600_000_000_000), "it was made after the copy")
    }

    /// Like exFAT: an empty item holds the name before the real one takes it.
    @Test func theNameHolderGoesAfterACrash() {
        let b = Bench()
        for kind in ["file", "folder"] {
            for (from, to) in [("work", "target"), ("source", "leaving"), ("leaving", "source")] {
                for old in ["in", "out"] where access(b.p(old), F_OK) == 0 { b.folder.remove(old) }
                b.folder.folder("in"); b.folder.folder("out")
                func make(_ path: String, _ isReal: Bool) { if kind == "file" { b.folder.file(path, isReal ? "real" : "") } else if isReal { b.folder.file(path + "/x", "real") } else { b.folder.folder(path) } }
                let places = ["source": "in/a", "leaving": "in/.test-1/a", "target": "out/a", "work": "out/.test-2/a"]
                b.folder.folder("in/.test-1"); b.folder.folder("out/.test-2")
                make(places[from]!, true)
                if from != "source", from != "leaving" { make("in/a", true) } else { make("out/a", true) }
                let source = try! Folder(b.p("in")), target = try! Folder(b.p("out"))
                let journal = b.worker.journal
                try! journal.takeLock()
                do {
                    let number = try journal.begin(ChangeNote(role: .change, of: nil, title: "Copy"))
                    try journal.add(.workFolder(b.p("in/.test-1"), disk: source.volume, number: source.facts!.number))
                    try journal.add(.workFolder(b.p("out/.test-2"), disk: target.volume, number: target.facts!.number))
                    let mark = Mark(try Folder(b.p("in")).facts("a") ?? Folder(b.p("in/.test-1")).facts("a")!)
                    try journal.add(.begin(Plan(kind: .cross, source: b.p("in/a"), target: b.p("out/a"), work: b.p("out/.test-2/a"), leaving: b.p("in/.test-1/a"), mark: mark, sourceDisk: source.volume, targetDisk: target.volume, sourceFolder: source.facts!.number, targetFolder: target.facts!.number)))
                    try journal.add(.placing(from == "work" ? Mark(Folder(b.p("out/.test-2")).facts("a")!) : Mark(target.facts("a")!), print: from == "work" ? 0 : b.worker.hand.fingerprint(target, "a")))
                    try journal.add(.holding(b.p(places[to]!), from: b.p(places[from]!)))
                    make(places[to]!, false)
                    journal.end(); journal.unlock()
                    #expect(number > 0)
                } catch { Issue.record(error) }
                _ = Bench.worker(b.p("notes"), b.trash, b.path).recover()
                #expect(b.leftovers.isEmpty)
                let name = kind == "file" ? "/a" : "/a/x"
                #expect(b.tree("in").count == (kind == "file" ? 2 : 3) && b.tree("in")[name]?.contains("real") == true, "\(kind) \(from): \(b.tree("in"))")
                if from == "work" { #expect(b.tree("out") == ["": "folder"], "\(b.tree("out"))") }
            }
        }
    }

    @Test func veryDeepFolders() {
        let b = Bench()
        b.folder.folder("in/top"); b.folder.folder("out")
        Worker.manyFiles()
        var here = open(b.p("in/top"), O_RDONLY)
        for _ in 0..<1200 { mkdirat(here, "d", 0o755); let next = openat(here, "d", O_RDONLY); close(here); here = next }
        close(here)
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) let b2 = b
        nonisolated(unsafe) var said: [Outcome] = []
        // As in the window: a queue has a small stack.
        DispatchQueue(label: "deep").async {
            said.append(b2.worker.perform(.copy([b2.p("in/top")], to: b2.p("out"))))
            for place in ["in/top", "out/top"] { said.append(b2.worker.perform(.deleteForGood([b2.p(place)]))) }
            gate.signal()
        }
        gate.wait()
        #expect(said.map(\.count) == [1, 1, 1], "\(said)")
    }

    @Test func aSlashIsFoundUnderAnAccent() {
        #expect(Names.check("sub/\u{301}y") == .slash)
        #expect(Names.check("a:b") == .colon && Names.check("a:b", was: "12:24") == nil)
        let b = Bench()
        b.folder.folder("in/sub"); b.folder.file("in/x", "x")
        #expect(b.worker.perform(.rename(b.p("in/x"), to: "sub/\u{301}y")).problems.first?.trouble == .slash && b.folder.text("in/x") == "x")
    }
}

@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct SecondReviewedDiskTests {
    @Test(arguments: [true, false]) func aFolderIsRenamedOnTheWayToAnotherDisk(kill: Bool) {
        let keeper = Bench(), disk = SmallDisk(keeper, "APFS")
        defer { disk.takeAway() }
        SecondReviewedTests.renamedAtEveryStep("disk/out", kill: kill) {
            for old in ["in", "better", "disk/out", "disk/better", "trash", "disk/trash", "notes"] where access(keeper.p(old), F_OK) == 0 { keeper.folder.remove(old) }
            keeper.folder.folder("trash"); keeper.folder.folder("disk/trash")
            return keeper
        }
    }

    /// The old one can't go to the Trash, so everything is taken back, the original too.
    @Test func noTrashForTheReplacedOne() {
        let (b, disk) = Bench.withDisk("APFS")
        defer { disk.takeAway() }
        b.folder.file("in/a", "new"); b.folder.file("disk/a", "old")
        b.trash.trouble = .noTrash
        #expect(b.worker.perform(.move([b.p("in/a")], to: disk.path), ask: { _ in (.replace, false) }).problems == [.init(name: "a", trouble: .noTrash)])
        #expect(b.folder.text("in/a") == "new" && b.folder.text("disk/a") == "old" && b.leftovers.isEmpty, "\(b.leftovers)")
    }

    @Test func undoOfAMoveThatLeftARest() {
        let (b, disk) = Bench.withDisk("APFS")
        defer { disk.takeAway() }
        for name in (1...30).map({ "f\($0)" }) + ["shut/keep"] { b.folder.file("in/dir/" + name, name) }
        SecondReviewedTests.hideProtected(b.p("in/dir/shut"), true)
        defer { SecondReviewedTests.hideProtected(b.p("in/dir/shut"), false) }
        #expect(b.worker.perform(.move([b.p("in/dir")], to: disk.path)).problems == [.init(name: "dir", trouble: .restStays)])
        #expect(b.tree("disk/dir").count == 33 && b.tree("in/dir").count < 33)
        #expect(b.worker.undo()?.problems == [.init(name: "dir", trouble: .partGone)])
        #expect(b.tree("disk/dir").count == 33 && b.leftovers.isEmpty)
    }

    /// Before the only other copy is deleted, what was brought back is on its disk.
    @Test func whatComesBackIsWrittenOutFirst() {
        let (b, disk) = Bench.withDisk("APFS")
        defer { disk.takeAway() }
        b.folder.file("in/a", String(repeating: "x", count: 3_000_000))
        _ = b.worker.perform(.move([b.p("in/a")], to: disk.path))
        b.trash.trouble = .noTrash
        nonisolated(unsafe) var events: [String] = []
        b.worker.hand.beforeChange = { events.append($0) }
        #expect(b.worker.undo()?.problems == [])
        let writes = events.lastIndex(of: "write")!, out = events.lastIndex(of: "write out"), synced = events.lastIndex(of: "sync"), removed = events[writes...].firstIndex(of: "remove")!
        #expect(synced.map { $0 > writes } == true && out.map { $0 > writes && $0 < removed } == true, "\(events)")
        #expect(b.folder.text("in/a")?.count == 3_000_000 && b.folder.text("disk/a") == nil)
    }

    @Test(arguments: ["ExFAT", "MS-DOS FAT32"], ["copy", "move"]) func endedBeforeEveryStepOnASimpleDisk(system: String, what: String) {
        let (b, disk) = Bench.withDisk(system)
        defer { disk.takeAway() }
        for (goal, from) in [("disk/out", "in"), ("disk/out", "disk/in")] {
            for step in 1...80 {
                for old in ["in", "disk/in", "disk/out", "notes"] where access(b.p(old), F_OK) == 0 { b.folder.remove(old) }
                b.folder.folder("in"); b.folder.folder("disk/out"); b.folder.file(from + "/a", "text"); b.folder.file(from + "/dir/b", "text")
                let ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", what, "-", b.p(goal), b.p(from + "/a"), b.p(from + "/dir")])
                let said = Bench.worker(b.p("notes"), b.trash, b.path).recover()
                for place in ["in", "disk/in", "disk/out"] where access(b.p(place), F_OK) == 0 {
                    for (path, value) in b.tree(place) where !path.contains("/._") { if value.hasPrefix("file") { #expect(value.contains("text"), "\(place), step \(step): \(path) \(value) \(said)") } else if path.hasSuffix("dir") { #expect(b.tree(place)[path + "/b"] != nil, "\(place), step \(step)") } }
                }
                #expect(b.leftovers.isEmpty)
                if ended != nil { #expect(step > 5); break }
            }
        }
    }
}
