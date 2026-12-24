import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

@Suite struct GatherTests {
    let b = Bench()
    init() {
        b.folder.file("in/a.txt", "a", changed: 1_600_000_000)
        b.folder.file("in/dir/b.txt", "b", changed: 1_600_000_001)
        b.folder.file("in/c", "c")
    }
    private var all: [String] { [b.p("in/a.txt"), b.p("in/dir")] }

    @Test func movesIntoANewFolderAndBackInOneStep() {
        let start = b.tree("in")
        let o = b.worker.perform(.gather(all, in: b.p("in"), name: "new"))
        #expect(o.problems == [] && o.count == 2 && o.results.first == b.p("in/new"), "\(o)")
        #expect(b.folder.text("in/new/a.txt") == "a" && b.folder.text("in/new/dir/b.txt") == "b" && b.folder.text("in/a.txt") == nil && b.leftovers.isEmpty)
        let end = b.tree("in")
        #expect(b.worker.undo()?.problems == [] && b.tree("in") == start && b.leftovers.isEmpty)
        #expect(b.worker.redo()?.problems == [] && b.tree("in") == end && b.leftovers.isEmpty)
        #expect(b.worker.undo()?.problems == [] && b.tree("in") == start && !b.worker.canUndo)
    }
    @Test func aTakenNameMakesAndMovesNothing() {
        let start = b.tree("in")
        let o = b.worker.perform(.gather(all, in: b.p("in"), name: "c"))
        #expect(o.problems == [.init(name: "c", trouble: .taken)] && o.count == 0 && b.tree("in") == start && !b.worker.canUndo && b.leftovers.isEmpty, "\(o)")
    }
    @Test func whatCanBeMovedIsMovedAndTheRestIsNamed() {
        let o = b.worker.perform(.gather(all + [b.p("in/nothing")], in: b.p("in"), name: "new"))
        #expect(o.count == 2 && o.problems == [.init(name: "nothing", trouble: .notThere)] && b.folder.text("in/new/a.txt") == "a")
    }
    @Test func noEmptyFolderStaysWhenNothingCouldBeMoved() {
        let start = b.tree("in")
        let o = b.worker.perform(.gather([b.p("in/nothing")], in: b.p("in"), name: "new"))
        #expect(o.count == 0 && o.results.isEmpty && b.tree("in") == start && !b.worker.canUndo && b.leftovers.isEmpty, "\(o)")
    }
    @Test func twoOfTheSameNameBothStay() {
        b.folder.file("in/dir/a.txt", "other")
        let o = b.worker.perform(.gather([b.p("in/a.txt"), b.p("in/dir/a.txt")], in: b.p("in"), name: "new"))
        #expect(o.problems == [] && b.folder.text("in/new/a.txt") == "a" && b.folder.text("in/new/a 2.txt") == "other", "\(o)")
    }
    @Test func endedBeforeEveryStep() { TidyingCrash.tryAll("gather") { b in [b.p("in"), b.p("in/a.txt"), b.p("in/dir")] } }
}

/// As `CrashTests`: ended before every single step. After the next start nothing is lost or hidden, and undo leads back to the start.
enum TidyingCrash {
    static func fill(_ b: Bench) {
        b.folder.file("in/a.txt", "new a", changed: 1_600_000_000); b.folder.file("in/b.txt", "new b"); b.folder.file("in/dir/deep/c.txt", "c"); b.folder.folder("out")
    }
    /// `paths` gives the goal of the change and then what it is done with.
    static func tryAll(_ what: String, isFinal: Bool = false, also: (Bench) -> Void = { _ in }, check: (Bench, Int) -> Void = { _, _ in }, _ paths: (Bench) -> [String]) {
        for step in 1...400 {
            let b = Bench()
            fill(b)
            also(b)
            let start = (b.tree("in"), b.tree("out"))
            let ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", what, "-"] + paths(b))
            let again = Bench.worker(b.p("notes"), b.trash, b.path)
            _ = again.recover()
            #expect(b.leftovers.isEmpty, "\(what), step \(step): \(b.leftovers)")
            #expect(again.recover().isEmpty)
            check(b, step)
            if !isFinal, again.canUndo { let o = again.undo(); #expect(o?.problems == [], "\(what), step \(step): \(String(describing: o))") }
            #expect(b.tree("in") == start.0 && b.tree("out") == start.1, "\(what), step \(step), was killed: \(ended == nil): \(b.tree("in").keys.sorted())")
            #expect(b.leftovers.isEmpty)
            if let ended {
                #expect(ended == 0 && step > 5, "\(what) needs \(step) steps, ended with \(ended)")
                return
            }
        }
        Issue.record("it never came to an end")
    }
}

@Suite struct LinkTests {
    let b = Bench()
    init() {
        b.folder.file("in/a.txt", "a")
        b.folder.file("in/dir/b.txt", "b")
        b.folder.folder("out")
        b.worker.home = b.path
    }
    private var all: [String] { [b.p("in/a.txt"), b.p("in/dir")] }
    private func leadsTo(_ name: String) throws -> String { try URL(resolvingAliasFileAt: URL(fileURLWithPath: b.p(name)), options: [.withoutUI, .withoutMounting]).path }
    private func goal(_ name: String) -> String? { try? FileManager.default.destinationOfSymbolicLink(atPath: b.p(name)) }

    @Test func anAliasIsNamedAsTheFinderDoesAndLeadsToTheOriginal() throws {
        let start = b.tree("in")
        let o = b.worker.perform(.alias(all, to: b.p("in")))
        #expect(o.problems == [] && o.results == [b.p("in/a.txt alias"), b.p("in/dir alias")] && b.leftovers.isEmpty, "\(o)")
        #expect(try URL(fileURLWithPath: b.p("in/dir alias")).resourceValues(forKeys: [.isAliasFileKey, .isSymbolicLinkKey]).isAliasFile == true)
        #expect(try leadsTo("in/a.txt alias") == b.p("in/a.txt") && leadsTo("in/dir alias") == b.p("in/dir"))
        _ = b.worker.perform(.alias([b.p("in/a.txt")], to: b.p("in")))
        #expect(try leadsTo("in/a.txt alias 2") == b.p("in/a.txt"))
        _ = b.worker.undo(); _ = b.worker.undo()
        #expect(b.tree("in") == start && b.leftovers.isEmpty)
        #expect(b.worker.redo()?.problems == [] && (try? leadsTo("in/dir alias")) == b.p("in/dir"))
    }
    @Test func aLinkBelowHomeIsRelative() {
        let start = b.tree("out")
        let o = b.worker.perform(.link(all, to: b.p("out")))
        #expect(o.problems == [] && goal("out/a.txt link") == "../in/a.txt" && goal("out/dir link") == "../in/dir" && b.folder.text("out/dir link/b.txt") == "b", "\(o)")
        #expect(b.worker.undo()?.problems == [] && b.tree("out") == start && b.folder.text("in/a.txt") == "a")
    }
    @Test func aLinkBesideItsOriginalIsItsName() {
        _ = b.worker.perform(.link([b.p("in/a.txt")], to: b.p("in")))
        #expect(goal("in/a.txt link") == "a.txt")
    }
    /// One end outside of Home: there the whole path stays right when the link is moved.
    @Test func elsewhereALinkHasTheWholePath() {
        b.worker.home = b.p("in")
        _ = b.worker.perform(.link([b.p("in/a.txt")], to: b.p("out")))
        #expect(goal("out/a.txt link") == b.p("in/a.txt"))
    }
    @Test func nothingIsMadeOfWhatIsNotThere() {
        let o = b.worker.perform(.link([b.p("in/no")], to: b.p("out")))
        #expect(o.problems == [.init(name: "no", trouble: .notThere)] && !b.worker.canUndo && b.leftovers.isEmpty)
    }
    @Test(arguments: ["link", "alias"]) func endedBeforeEveryStep(what: String) { TidyingCrash.tryAll(what) { b in [b.p("out"), b.p("in/a.txt"), b.p("in/dir")] } }
}

@Suite struct RenameManyTests {
    let b = Bench()
    init() {
        for name in ["a", "b", "c"] { b.folder.file("in/" + name, "was " + name, changed: 1_600_000_000) }
        b.folder.folder("in/dir")
    }
    private func rename(_ pairs: [(String, String)]) -> Outcome { b.worker.perform(.renameMany(pairs.map { Renaming(b.p("in/" + $0.0), to: $0.1) })) }
    private var texts: [String: String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: b.p("in"))) ?? []
        return Dictionary(uniqueKeysWithValues: names.map { ($0, b.folder.text("in/" + $0) ?? "folder") })
    }
    private func thereAndBack(_ pairs: [(String, String)], _ expected: [String: String], _ place: SourceLocation = #_sourceLocation) {
        let start = b.tree("in")
        let o = rename(pairs)
        #expect(o.problems == [] && texts == expected && b.leftovers.isEmpty, "\(o) \(texts)", sourceLocation: place)
        #expect(o.count == o.results.count && o.count == pairs.filter { $0.0 != $0.1 }.count, sourceLocation: place)
        #expect(b.worker.undo()?.problems == [] && b.tree("in") == start && b.leftovers.isEmpty, "\(b.tree("in"))", sourceLocation: place)
        #expect(b.worker.redo()?.problems == [] && texts == expected && b.leftovers.isEmpty, sourceLocation: place)
        #expect(b.worker.undo()?.problems == [] && b.tree("in") == start && !b.worker.canUndo, sourceLocation: place)
    }
    @Test func allInOneStep() {
        thereAndBack([("a", "x"), ("b", "y"), ("c", "c"), ("dir", "folder")], ["x": "was a", "y": "was b", "c": "was c", "folder": "folder"])
    }
    @Test func namesChangePlaces() {
        thereAndBack([("a", "b"), ("b", "a")], ["a": "was b", "b": "was a", "c": "was c", "dir": "folder"])
        thereAndBack([("a", "b"), ("b", "c"), ("c", "a")], ["b": "was a", "c": "was b", "a": "was c", "dir": "folder"])
    }
    @Test func oneTakesTheNameAnotherGivesUp() {
        thereAndBack([("a", "b"), ("b", "c"), ("c", "d")], ["b": "was a", "c": "was b", "d": "was c", "dir": "folder"])
    }
    @Test func onlyUpperAndLowerCase() {
        thereAndBack([("a", "A"), ("b", "B")], ["A": "was a", "B": "was b", "c": "was c", "dir": "folder"])
    }
    @Test(arguments: [[("a", "x"), ("b", "c")], [("a", "x"), ("b", "x")], [("a", "x"), ("no", "y")], [("a", "x"), ("b", "y/z")], [("a", "x"), ("b", "C")]])
    func allOrNone(pairs: [(String, String)]) {
        let start = b.tree("in")
        let o = rename(pairs)
        #expect(!o.problems.isEmpty && o.count == 0 && o.results.isEmpty && b.tree("in") == start && !b.worker.canUndo && b.leftovers.isEmpty, "\(o)")
    }
    /// Something else takes a new name after everything has been looked at: what was renamed already goes back.
    @Test func allOrNoneAlsoWhenANameIsTakenAtTheLastMoment() {
        let late = b.p("in/y")
        nonisolated(unsafe) var renames = 0
        b.worker.hand.beforeChange = { what in
            guard what == "rename" else { return }
            renames += 1
            if renames == 3 { try! Data("late".utf8).write(to: URL(fileURLWithPath: late)) }
        }
        let o = rename([("a", "x"), ("b", "y")])
        #expect(o.problems == [.init(name: "b", trouble: .taken)] && o.count == 0 && texts == ["a": "was a", "b": "was b", "c": "was c", "y": "late", "dir": "folder"], "\(o) \(texts)")
        #expect(!b.worker.canUndo && b.leftovers.isEmpty)
    }
    @Test func stoppedHalfWayAllGoesBack() {
        let start = b.tree("in")
        var asked = 0
        let o = b.worker.perform(.renameMany([Renaming(b.p("in/a"), to: "b"), Renaming(b.p("in/b"), to: "a")]), goOn: { asked += 1; return asked < 4 })
        #expect(o.isStopped && o.count == 0 && b.tree("in") == start && !b.worker.canUndo && b.leftovers.isEmpty, "\(o) \(texts)")
    }
    @Test func endedBeforeEveryStep() {
        TidyingCrash.tryAll("rename", also: { b in b.folder.file("in/c", "c") }, check: { b, step in
            let names = Set((try? FileManager.default.contentsOfDirectory(atPath: b.p("in"))) ?? [])
            #expect(names == ["a.txt", "b.txt", "c", "dir"] || names == ["a.txt", "b.txt", "C", "dir"], "all or none, step \(step): \(names)")
        }) { b in [b.p("out"), b.p("in/a.txt"), "b.txt", b.p("in/b.txt"), "a.txt", b.p("in/c"), "C"] }
    }
}

@Suite struct RenameAsideTests {
    /// After a crash in the middle of names changing places, something new has one of the names. Nothing may stay under a hidden name.
    @Test func nothingStaysHidden() {
        for step in 1...200 {
            let b = Bench()
            b.folder.file("in/a", "was a"); b.folder.file("in/b", "was b"); b.folder.folder("out")
            let ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", "rename", "-", b.p("out"), b.p("in/a"), "b", b.p("in/b"), "a"])
            let taken = ["a", "b"].first { !FileManager.default.fileExists(atPath: b.p("in/" + $0)) }
            if let taken { b.folder.file("in/" + taken, "new") }
            _ = Bench.worker(b.p("notes"), b.trash, b.path).recover()
            let names = (try? FileManager.default.contentsOfDirectory(atPath: b.p("in"))) ?? []
            let texts = Set(names.compactMap { b.folder.text("in/" + $0) })
            #expect(!names.contains { $0.hasPrefix(".") } && texts.isSuperset(of: ["was a", "was b"]), "step \(step): \(names)")
            if ended != nil { return }
        }
        Issue.record("it never came to an end")
    }
}

@Suite struct TrashTests {
    let b = Bench()
    init() {
        b.folder.file("in/a.txt", "a"); b.folder.file("in/dir/b.txt", "b"); b.folder.file("in/dir/deep/c.txt", "c"); b.folder.folder("out")
        b.folder.folder(".Trash")
        b.worker.home = b.path
        b.trash = StandInTrash(b.path + "/.Trash")
        // The stand-in would take a folder "trash" above an item for the Trash of its disk.
        rmdir(b.p("trash"))
    }
    private func trashed(_ names: String...) -> [String] {
        _ = b.worker.perform(.trash(names.map { b.p("in/" + $0) }))
        return names.map { b.p(".Trash/" + $0) }
    }
    private func back(_ paths: [String], makesFolder: Bool = false, ask: Conflict.Answer = .stop) -> Outcome {
        let origins = b.worker.origins(paths)
        return b.worker.perform(.putBack(paths.compactMap { path in origins[path].map { PutBack(path, to: $0, makesFolder: makesFolder) } }), ask: { _ in (ask, false) })
    }

    @Test func whatWasThrownAwayGoesBackToWhereItWas() {
        let start = b.tree("in"), paths = trashed("a.txt", "dir")
        #expect(b.worker.origins(paths) == [paths[0]: b.p("in/a.txt"), paths[1]: b.p("in/dir")])
        let o = back(paths)
        #expect(o.problems == [] && o.count == 2 && b.tree("in") == start && b.tree(".Trash") == ["": "folder"] && b.leftovers.isEmpty, "\(o)")
        #expect(b.worker.undo()?.problems == [] && b.tree("in") == ["": "folder"] && b.folder.text(".Trash/dir/b.txt") == "b")
        #expect(b.worker.redo()?.problems == [] && b.tree("in") == start)
    }
    @Test func theNameItHadComesBackAlsoWhenTheTrashGaveItAnother() {
        _ = trashed("a.txt")
        b.folder.file("in/a.txt", "second")
        _ = b.worker.perform(.trash([b.p("in/a.txt")]))
        let o = back([b.p(".Trash/1 a.txt")])
        #expect(o.problems == [] && b.folder.text("in/a.txt") == "second", "\(o)")
    }
    @Test func nothingIsOverwritten() {
        let paths = trashed("a.txt")
        b.folder.file("in/a.txt", "new one")
        #expect(back(paths).isStopped && b.folder.text("in/a.txt") == "new one" && b.folder.text(".Trash/a.txt") == "a")
        #expect(back(paths, ask: .keepBoth).problems == [] && b.folder.text("in/a 2.txt") == "a" && b.folder.text("in/a.txt") == "new one")
        _ = b.worker.undo()
        let o = back(paths, ask: .replace)
        #expect(o.problems == [] && b.folder.text("in/a.txt") == "a", "\(o) \(b.tree(".Trash"))")
        #expect(b.tree(".Trash").values.contains { $0.hasPrefix("file new one ") }, "what made room is in the Trash: \(b.tree(".Trash"))")
    }
    @Test func aFolderThatIsGoneIsMadeAgainOnlyIfAsked() {
        _ = b.worker.perform(.trash([b.p("in/dir/deep/c.txt")]))
        _ = b.worker.perform(.deleteForGood([b.p("in/dir")]))
        let paths = [b.p(".Trash/c.txt")], start = b.tree("in")
        #expect(back(paths).problems == [.init(name: "c.txt", trouble: .folderGone)] && b.tree("in") == start)
        #expect(back(paths, makesFolder: true).problems == [] && b.folder.text("in/dir/deep/c.txt") == "c" && b.leftovers.isEmpty)
        #expect(b.worker.undo()?.problems == [] && b.tree("in") == start && b.folder.text(".Trash/c.txt") == "c")
    }
    @Test func onlyOutOfATrash() {
        let o = b.worker.perform(.putBack([PutBack(b.p("in/a.txt"), to: b.p("out/a.txt"), makesFolder: false)]))
        #expect(o.problems == [.init(name: "a.txt", trouble: .forbidden)] && b.folder.text("in/a.txt") == "a")
    }
    @Test func whereTheFinderPutItIsReadFromItsNotes() throws {
        b.folder.file(".Trash/plan 10.22.txt", "p")
        let folder = String(b.p("out").dropFirst()) + "/"
        try FinderStore.putBack([(name: "plan 10.22.txt", folder: folder, old: "plan.txt"), (name: "gone", folder: folder, old: "gone"),
                                 (name: "bad", folder: "../../", old: "x")]).write(to: URL(fileURLWithPath: b.p(".Trash/.DS_Store")))
        b.folder.file(".Trash/bad")
        let path = b.p(".Trash/plan 10.22.txt")
        #expect(b.worker.origins([path, b.p(".Trash/bad")]) == [path: b.p("out/plan.txt")])
        #expect(back([path]).problems == [] && b.folder.text("out/plan.txt") == "p")
    }
    /// The notes of another disk count from the top of that disk.
    @Test func theTrashOfAnotherDisk() throws {
        let trash = "vol/.Trashes/\(getuid())"
        b.folder.file(trash + "/x", "x"); b.folder.folder("vol/f")
        try FinderStore.putBack([(name: "x", folder: "f/", old: "x")]).write(to: URL(fileURLWithPath: b.p(trash + "/.DS_Store")))
        let path = b.p(trash + "/x")
        #expect(b.worker.origins([path]) == [path: b.p("vol/f/x")])
        #expect(back([path]).problems == [] && b.folder.text("vol/f/x") == "x")
    }
    /// A link on a disk must not lead what is put back from it somewhere else.
    @Test func theNotesOfAnotherDiskDoNotLeadOffIt() throws {
        let trash = "vol/.Trashes/\(getuid())"
        b.folder.file(trash + "/x", "x"); b.folder.link("vol/away", to: b.p("out")); b.folder.link("vol/abs", to: b.p("in"))
        try FinderStore.putBack([(name: "x", folder: "away/", old: "x")]).write(to: URL(fileURLWithPath: b.p(trash + "/.DS_Store")))
        #expect(b.worker.origins([b.p(trash + "/x")]).isEmpty)
        try FinderStore.putBack([(name: "x", folder: "abs/new/", old: "x")]).write(to: URL(fileURLWithPath: b.p(trash + "/.DS_Store")))
        #expect(b.worker.origins([b.p(trash + "/x")]).isEmpty)
    }
    /// Emptying ended at any moment leaves each thing whole or gone, and nothing hidden behind.
    @Test func emptyingEndedBeforeEveryStep() {
        TidyingCrash.tryAll("empty", isFinal: true, also: { b in
            b.folder.folder(".Trash"); b.folder.file(".Trash/x", "x"); b.folder.file(".Trash/d/y", "y")
        }, check: { b, step in
            #expect(b.folder.text(".Trash/x") == nil || b.folder.text(".Trash/x") == "x", "step \(step)")
            #expect(b.folder.text("in/a.txt") != nil, "step \(step)")
        }) { b in [b.p(".Trash/x"), b.p(".Trash/d")] }
    }
    /// Notes that are cut off or nonsense say nothing, and nothing else happens.
    @Test func brokenNotesOfTheFinderSayNothing() throws {
        b.folder.file(".Trash/x", "x")
        let good = FinderStore.putBack([(name: "x", folder: "f/", old: "x")])
        var random = SystemRandomNumberGenerator()
        for i in 0..<600 {
            var data = good
            if i < 100 { data = data.prefix(i * 80) } else { for _ in 0..<(1 + i % 40) { data[Int.random(in: 0..<data.count, using: &random)] = UInt8.random(in: 0...255, using: &random) } }
            try data.write(to: URL(fileURLWithPath: b.p(".Trash/.DS_Store")))
            _ = b.worker.origins([b.p(".Trash/x")])
        }
        try Data("not one".utf8).write(to: URL(fileURLWithPath: b.p(".Trash/.DS_Store")))
        #expect(b.worker.origins([b.p(".Trash/x")]).isEmpty)
    }

    @Test func whatIsInTheTrashIsCountedWithoutFollowingLinks() {
        _ = trashed("a.txt", "dir")
        b.folder.link(".Trash/away", to: b.p("out"))
        b.folder.file("out/big", String(repeating: "x", count: 100_000))
        b.folder.file(".Trash/.DS_Store", "notes")
        let c = b.worker.trashContents([b.p(".Trash"), b.p("no/such")])
        #expect(Set(c.paths.map(Paths.last)) == ["a.txt", "dir", "away"] && c.size == 3 && c.closed.isEmpty, "\(c)")
    }
    @Test func emptyingGoesOnPastWhatCannotBeDeleted() {
        _ = trashed("a.txt", "dir")
        b.folder.link(".Trash/away", to: b.p("out"))
        b.folder.file("out/keep", "k")
        chflags(b.p(".Trash/a.txt"), UInt32(UF_IMMUTABLE))
        defer { chflags(b.p(".Trash/a.txt"), 0) }
        let asked = b.worker.trashContents([b.p(".Trash")]).paths
        b.folder.file(".Trash/came later", "l")
        let o = b.worker.perform(.emptyTrash(asked))
        #expect(o.problems == [.init(name: "a.txt", trouble: .locked)] && o.count == 2, "\(o)")
        #expect(Set(b.tree(".Trash").keys) == ["", "/a.txt", "/came later"] && b.folder.text("out/keep") == "k" && b.leftovers.isEmpty)
        #expect(b.worker.undo()?.problems != [], "what is deleted for good does not come back")
    }
    @Test func emptyingTakesNothingFromElsewhere() {
        let o = b.worker.perform(.emptyTrash([b.p("in/a.txt")]))
        #expect(o.problems == [.init(name: "a.txt", trouble: .forbidden)] && b.folder.text("in/a.txt") == "a")
    }
    @Test func puttingBackEndedBeforeEveryStep() {
        TidyingCrash.tryAll("putBack", also: { b in
            b.folder.folder(".Trash"); b.folder.file(".Trash/x", "x"); b.folder.file(".Trash/y", "y")
        }, check: { b, step in
            #expect((b.folder.text(".Trash/x") ?? b.folder.text("out/gone/x")) == "x" && (b.folder.text(".Trash/y") ?? b.folder.text("in/y")) == "y", "step \(step)")
        }) { b in [b.p("out"), b.p(".Trash/x"), b.p("out/gone/x"), b.p(".Trash/y"), b.p("in/y")] }
    }
}
enum Paths { static func last(_ path: String) -> String { (path as NSString).lastPathComponent } }
