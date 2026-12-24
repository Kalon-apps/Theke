import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// What the thirteenth review found.
@Suite(.serialized) struct ThirteenthReviewTests {
    private func isLocked(_ p: String) -> Bool { var s = stat(); return lstat(p, &s) == 0 && s.st_flags & UInt32(UF_IMMUTABLE) != 0 }

    /// Names change places while an editor saves one of the files the usual way, as a new file under the old name.
    /// At every moment, and with every end: nothing is hidden, and each name leads to its own words.
    @Test(arguments: ["taken", "stopped", "fine"]) func savedWhileManyAreRenamed(end: String) {
        for moment in 1...8 { for last in end == "stopped" ? Array(2...9) : [0] {
            let b = Bench(), dir = b.p("in")
            for n in ["a", "b", "c"] { b.folder.file("in/" + n, "was " + n) }
            nonisolated(unsafe) var n = 0
            b.worker.hand.beforeChange = { _ in
                n += 1
                if n == moment, access(dir + "/a", F_OK) == 0 { try! Data("saved a".utf8).write(to: URL(fileURLWithPath: dir + "/zz")); rename(dir + "/zz", dir + "/a") }
                if n == 1, end == "taken" { try! Data("other d".utf8).write(to: URL(fileURLWithPath: dir + "/d")) }
            }
            let o = b.worker.perform(.renameMany([Renaming(b.p("in/a"), to: "b"), Renaming(b.p("in/b"), to: "a"), Renaming(b.p("in/c"), to: "d")]), goOn: { end != "stopped" || n < last })
            b.worker.hand.beforeChange = nil
            _ = Bench.worker(b.p("notes"), b.trash, b.path).recover()
            let now = texts(b, "in"), at = "\(end) \(moment) \(last): \(o.problems) \(now)"
            #expect(b.leftovers.isEmpty && now.count == (end == "taken" ? 4 : 3), "\(at) \(b.leftovers)")
            if o.count == 0 { #expect(now["a"]?.hasSuffix(" a") == true && now["b"] == "was b" && now["c"] == "was c", "\(at)") }
        } }
    }
    private func texts(_ b: Bench, _ folder: String) -> [String: String] {
        Dictionary(uniqueKeysWithValues: ((try? FileManager.default.contentsOfDirectory(atPath: b.p(folder))) ?? []).map { ($0, String(decoding: FileManager.default.contents(atPath: b.p(folder + "/" + $0)) ?? Data(), as: UTF8.self)) })
    }
    @Test func theCopyOfALockedFileIsNotLocked() {
        struct None: TrashCan { func put(_ path: String) throws -> String { throw NSError(domain: NSCocoaErrorDomain, code: NSFeatureUnsupportedError) } }
        let b = Bench()
        b.folder.file("in/dir/deep/x.txt", "x"); b.folder.folder("out")
        chflags(b.p("in/dir/deep/x.txt"), UInt32(UF_IMMUTABLE)); chflags(b.p("in/dir/deep"), UInt32(UF_IMMUTABLE))
        defer { for p in ["in/dir/deep", "out/dir/deep", "in/dir/deep/x.txt", "out/dir/deep/x.txt"] { chflags(b.p(p), 0) } }
        let w = Bench.worker(b.p("notes"), None(), b.path)
        #expect(w.perform(.copy([b.p("in/dir")], to: b.p("out"))).problems == [])
        #expect(!isLocked(b.p("out/dir/deep/x.txt")) && !isLocked(b.p("out/dir/deep")) && isLocked(b.p("in/dir/deep/x.txt")) && isLocked(b.p("in/dir/deep")))
        #expect(w.undo()?.problems == [] && access(b.p("out/dir"), F_OK) != 0)
    }
    /// A disk that can't refuse a taken name: another program writes into the empty file that holds it.
    @Test func whatIsWrittenIntoTheHolderStays() throws {
        for isFolder in [false, true] {
            let b = Bench(); b.folder.folder("out")
            if isFolder { b.folder.folder("in/a") } else { b.folder.file("in/a", "mine") }
            let goal = b.p("out/a")
            b.worker.hand.beforeChange = { if $0 == "held" { try! Data("other".utf8).write(to: URL(fileURLWithPath: isFolder ? goal + "/x" : goal)) } }
            #expect(throws: Trouble.taken) { try b.worker.hand.renameByReserving(Folder(b.p("in")), "a", Folder(b.p("out")), "a") }
            #expect(texts(b, isFolder ? "out/a" : "out").values.contains("other") && access(b.p("in/a"), F_OK) == 0)
        }
    }
    @Test func aFileOfTheFinderAlone() {
        let b = Bench(); b.folder.file("in/.DS_Store", "abc"); b.folder.file("in/a", "a"); b.folder.folder("out")
        #expect(b.worker.perform(.compress([b.p("in/.DS_Store")], to: b.p("out/one.zip"), .zip)).problems == [])
        #expect(b.worker.perform(.compress([b.p("in/.DS_Store"), b.p("in/a")], to: b.p("out/two.zip"), .zip)).problems == [])
        for n in ["one", "two"] { _ = b.worker.perform(.extract([b.p("out/\(n).zip")], to: b.folder.folder("x\(n)"))) }
        #expect((FileManager.default.contents(atPath: b.p("out/one.zip"))?.count ?? 0) > 100, "an empty archive")
        #expect(texts(b, "xtwo") == ["a": "a"], "\(texts(b, "xtwo"))")
    }
    @Test func whetherMoreCanFollow() {
        let b = Bench()
        for n in ["a", "b", "dir/c", "dir/d"] { b.folder.file("in/" + n, n); b.folder.file("out/" + n, "old") }
        func asked(_ names: [String]) -> [String] {
            nonisolated(unsafe) var all: [String] = []
            _ = b.worker.perform(.copy(names.map { b.p("in/" + $0) }, to: b.p("out"))) { c in all.append(Worker.name(c.source) + (c.canBeFollowed ? " +" : "")); return (c.canMerge ? .merge : .skip, false) }
            return all
        }
        #expect(asked(["a"]) == ["a"] && asked(["a", "b"]) == ["a +", "b"])
        #expect(asked(["dir"]) == ["dir", "c +", "d"], "\(asked(["dir"]))")
    }
}
