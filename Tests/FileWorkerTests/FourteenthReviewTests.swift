import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

@Suite(.serialized) struct FourteenthReviewTests {
    /// Ended before every step: afterwards it is there and can be undone, or it is not there.
    @Test(arguments: ["newFolder", "newFile"]) func nothingIsMadeWithoutANote(kind: String) {
        for step in 1...50 {
            let b = Bench()
            b.folder.folder("in")
            let ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", kind, "-", b.p("in"), "-"])
            let again = Bench.worker(b.p("notes"), b.trash, b.path)
            _ = again.recover()
            let isThere = access(b.p("in/new"), F_OK) == 0
            #expect(b.leftovers.isEmpty && isThere == again.canUndo, "step \(step): there \(isThere), can be undone \(again.canUndo), \(b.leftovers)")
            if ended != nil { #expect(ended == 0 && isThere && step > 3); return }
        }
        Issue.record("it never came to an end")
    }
    /// One protected file deep inside, and links that lead nowhere, which protect nothing.
    @Test func whatCanNotGoIsSeenBeforeAnythingGoes() {
        let b = Bench()
        for name in ["a", "z", "deep/keep", "deep/more"] { b.folder.file("in/dir/" + name, name) }
        b.folder.link("in/dir/lost", to: "/nowhere")
        SecondReviewedTests.protect(b.p("in/dir/deep/keep"), true)
        let before = b.tree("in")
        #expect(b.worker.perform(.deleteForGood([b.p("in/dir")])).problems == [.init(name: "dir/deep/keep", trouble: .noPermission)])
        #expect(b.tree("in") == before && b.leftovers.isEmpty)
        SecondReviewedTests.protect(b.p("in/dir/deep/keep"), false)
        #expect(b.worker.perform(.deleteForGood([b.p("in/dir")])).problems == [] && b.tree("in") == ["": "folder"])
    }
    @Test func bothLockedArchivesAreNamed() {
        let b = Bench(); b.folder.file("a/one", "1"); b.folder.file("b/two", "2"); b.folder.folder("out")
        runTool("/usr/bin/zip", ["-q", "-P", "x", "x.zip", "one"], in: b.p("a")); runTool("/usr/bin/zip", ["-q", "-P", "x", "x.zip", "two"], in: b.p("b"))
        #expect(b.worker.perform(.extract([b.p("a/x.zip"), b.p("b/x.zip")], to: b.p("out"))).locked == [b.p("a/x.zip"), b.p("b/x.zip")])
        #expect(b.worker.perform(.extract([b.p("a/x.zip"), b.p("b/x.zip")], to: b.p("out"), password: "x")).locked == [])
    }
}
