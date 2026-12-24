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
    static func tryAll(_ what: String, also: (Bench) -> Void = { _ in }, check: (Bench, Int) -> Void = { _, _ in }, _ paths: (Bench) -> [String]) {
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
            if again.canUndo { let o = again.undo(); #expect(o?.problems == [], "\(what), step \(step): \(String(describing: o))") }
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
