import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

@Suite(.serialized) struct FourteenthReviewTests {
    /// What is said not to be done is not there either.
    @Test func nothingIsMadeWithoutANote() {
        let b = Bench()
        b.folder.folder("in")
        #expect(b.worker.perform(.newFolder(in: b.p("in"), name: "first")).problems == [])
        chmod(b.p("notes"), 0o500); defer { chmod(b.p("notes"), 0o700) }
        for change in [Change.newFolder(in: b.p("in"), name: "second"), .newFile(in: b.p("in"), name: "second")] {
            let o = b.worker.perform(change)
            #expect((access(b.p("in/second"), F_OK) == 0) == (o.count == 1), "\(o)")
        }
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
