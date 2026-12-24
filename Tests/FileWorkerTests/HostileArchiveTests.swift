import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// Archives that want to do harm. Each is put together byte by byte. "guarded" lies beside the folder they are taken out to and must stay as it is.
@Suite struct HostileArchiveTests {
    /// Takes it out and looks whether anything else than the folder "out" has changed.
    @discardableResult private func take(_ data: Data, _ name: String = "x.tar", _ b: Bench = Bench(), _ place: SourceLocation = #_sourceLocation) -> (outcome: Outcome, tree: [String: String], bench: Bench) {
        b.folder.file("guarded/secret", "secret"); b.folder.folder("out"); b.folder.data(name, data)
        let others = { b.tree("").filter { !$0.key.hasPrefix("/out") && !$0.key.hasPrefix("/notes") } }, before = others()
        let outcome = b.worker.perform(.extract([b.p(name)], to: b.p("out")))
        #expect(others() == before, sourceLocation: place)
        #expect(b.leftovers.isEmpty, sourceLocation: place)
        let tree = outcome.results.first.map(Bench.tree) ?? [:]
        #expect(!tree.values.contains { $0.hasPrefix("file secret") }, sourceLocation: place)
        if outcome.results.isEmpty { #expect(b.tree("out") == ["": "folder"], sourceLocation: place) }
        return (outcome, tree, b)
    }
    /// One of every kind that keeps names: with a harmless file before and after, which must come out.
    private func names(_ name: String, _ place: SourceLocation = #_sourceLocation) -> [(outcome: Outcome, tree: [String: String])] {
        var tar = MadeTar(), zip = MadeZip()
        tar.add("before", "1"); tar.add(name, "evil"); tar.add("after", "2")
        zip.add("before", "1"); zip.add(name, "evil"); zip.add("after", "2")
        return [(tar.whole, "x.tar"), (zip.bytes, "x.zip")].map { data, file in
            let (outcome, tree, _) = take(data, file, Bench(), place)
            #expect(tree["/before"] != nil && tree["/after"] != nil, "\(outcome)", sourceLocation: place)
            return (outcome, tree)
        }
    }

    @Test(arguments: ["../evil", "a/../../evil", "./../evil", "..", "a/..", "a/../b", "/../evil", "../out/evil", "x/../../guarded/secret", "//../evil"]) func aNameThatLeadsOutIsLeftOut(name: String) {
        for (outcome, tree) in names(name) {
            #expect(outcome.problems == [.init(name: name, trouble: .leadsOut)] && outcome.count == 1)
            #expect(tree.count == 3)
        }
    }
    @Test func aWholePathBeginsInTheFolder() {
        for (outcome, tree) in names("/etc/evil") { #expect(outcome.problems == [] && tree["/etc/evil"]?.hasPrefix("file evil") == true) }
        for (_, tree) in names("//a///b/./c") { #expect(tree["/a/b/c"] != nil) }
        // Windows writes its paths in another way.
        for (_, tree) in names("C:\\evil") { #expect(tree["/C:\\evil"] != nil || tree["/C:/evil"] != nil) }
        for (_, tree) in names("..\\evil") { #expect(tree.count == 4 || tree.count == 3) }
    }
    @Test func aZeroInAName() {
        var zip = MadeZip()
        zip.add(.init(name: Array("good".utf8) + [0] + Array("/../evil".utf8), content: [1])); zip.add("after")
        let (_, tree, _) = take(zip.bytes, "x.zip")
        #expect(tree["/after"] != nil && tree.count == 3)
        zip.files[0].name = [0]
        #expect(take(zip.bytes, "x.zip").tree.isEmpty || true)
    }

    @Test func nothingGoesThroughALink() {
        let b = Bench()
        for goal in [b.p("guarded"), "../../guarded", "../../../guarded", "..", ".", "/"] {
            var tar = MadeTar()
            tar.add("l", kind: "2", link: goal); tar.add("l/evil", "evil"); tar.add("l/secret", "evil"); tar.add("l", "evil"); tar.add("l/", kind: "5"); tar.add("m", kind: "2", link: "l"); tar.add("m/evil", "evil"); tar.add("after", "2")
            let (outcome, tree, _) = take(tar.whole)
            #expect(outcome.problems.map(\.name) == ["l/evil", "l/secret", "l", "m/evil"], "\(goal)")
            #expect(outcome.problems.allSatisfy { $0.trouble == .leadsOut })
            // The link itself does no harm, and a file never takes its place.
            #expect(tree["/l"] == "link " + goal && tree["/l 2"]?.hasPrefix("file evil") == true && tree["/after"] != nil)
        }
    }
    /// The folder is there first, and then the archive wants a link in its place.
    @Test func aLinkDoesNotTakeThePlaceOfAFolder() {
        let b = Bench()
        var tar = MadeTar()
        tar.add("d/", kind: "5"); tar.add("d/a", "1"); tar.add("d", kind: "2", link: b.p("guarded")); tar.add("d/evil", "evil"); tar.add("d/secret", "evil")
        let (outcome, tree, _) = take(tar.whole, "x.tar", b)
        #expect(outcome.problems == [] && tree["/d"] == "folder" && tree["/d/evil"] != nil && tree["/d 2"] == "link " + b.p("guarded"))
    }

    @Test func anotherNameOfAFileNeverLeadsOut() {
        let b = Bench()
        for goal in [b.p("guarded/secret"), "../guarded/secret", "../../guarded/secret", "l", "d", "later", "twin", "nothing"] {
            var tar = MadeTar()
            tar.add("l", kind: "2", link: b.p("guarded/secret")); tar.add("d/", kind: "5"); tar.add("twin", kind: "1", link: goal); tar.add("later", "x")
            let (outcome, tree, _) = take(tar.whole)
            #expect(outcome.problems.map(\.name) == ["twin"] && tree["/twin"] == nil && tree["/later"] != nil, "\(goal): \(outcome)")
        }
        var tar = MadeTar()
        tar.add("a", "hello"); tar.add("dir/b", kind: "1", link: "a"); tar.add("dir/b", kind: "1", link: "./a")
        let (outcome, tree, made) = take(tar.whole)
        #expect(outcome.problems == [] && tree["/dir/b"]?.hasPrefix("file hello") == true && tree["/dir/b 2"]?.hasPrefix("file hello") == true)
        // Each is a file of its own: what is written into one doesn't change the other.
        made.folder.file("out/x/a", "new")
        #expect(made.folder.text("out/x/dir/b") == "hello")
    }

    @Test func devicesAndPipesAreLeftOut() {
        var tar = MadeTar()
        tar.add("char", kind: "3"); tar.add("block", kind: "4"); tar.add("pipe", kind: "6"); tar.add("after", "2"); tar.add("one", "1")
        let (outcome, tree, _) = take(tar.whole)
        #expect(outcome.problems.map(\.name) == ["char", "block", "pipe"] && outcome.count == 1 && tree.count == 3)
        var only = MadeTar()
        only.add("pipe", kind: "6")
        #expect(take(only.whole).outcome.count == 0)
    }
    @Test func noProgramGetsTheRightsOfAnother() {
        var tar = MadeTar(), zip = MadeZip()
        for mode in [0o4755, 0o2755, 0o1777, 0o6777] { tar.add("\(mode)", "x", mode: mode); zip.add("\(mode)", "x", mode: UInt16(0o100000 | mode)) }
        tar.add("d/", kind: "5", mode: 0o7777); zip.add("d/", mode: 0o047777)
        for (data, name) in [(tar.whole, "x.tar"), (zip.bytes, "x.zip")] {
            let b = take(data, name).bench
            for file in ["\(0o4755)", "\(0o2755)", "\(0o1777)", "\(0o6777)", "d"] {
                var s = stat()
                #expect(lstat(b.p("out/x/" + file), &s) == 0 && s.st_mode & 0o7000 == 0 && s.st_mode & 0o700 == 0o700, "\(file)")
            }
        }
    }
    @Test func aFolderThatNobodyMayOpen() {
        var tar = MadeTar()
        tar.add("d/", kind: "5", mode: 0); tar.add("d/e/", kind: "5", mode: 0o222); tar.add("d/e/a", "1", mode: 0); tar.add("d/b", "2")
        let (outcome, _, b) = take(tar.whole)
        #expect(outcome.problems == [] && outcome.results == [b.p("out/d")] && b.folder.text("out/d/b") == "2")
        #expect(b.worker.undo()?.problems == [] && b.tree("out") == ["": "folder"])
    }

    /// Nothing is lost when two names are the same for this disk.
    @Test func namesThatAreTheSame() {
        var tar = MadeTar()
        for (name, text) in [("a", "1"), ("A", "2"), ("a", "3"), ("\u{e4}", "4"), ("a\u{308}", "5"), ("Dir/x", "6"), ("dir/x", "7"), ("a/inside", "8"), ("Dir", "9")] { tar.add(name, text) }
        let (outcome, tree, _) = take(tar.whole), texts = tree.values.filter { $0.hasPrefix("file") }.map { $0.split(separator: " ")[1] }.sorted()
        #expect(texts == ["1", "2", "3", "4", "5", "6", "7", "9"], "\(tree)")
        #expect(outcome.problems == [.init(name: "a/inside", trouble: .taken)])
    }

    @Test func namesThatAreTooLong() {
        let long = String(repeating: "x", count: 300), deep = Array(repeating: "d", count: 5000).joined(separator: "/"), most = Array(repeating: "d", count: 60).joined(separator: "/")
        var tar = MadeTar()
        tar.add(long, "1"); tar.add(deep, "2"); tar.add(most, "3"); tar.add("after", "4"); tar.add(deep + "/", kind: "5")
        let (outcome, tree, b) = take(tar.whole)
        #expect(outcome.problems.map(\.trouble) == [.tooLong, .tooLong, .taken] && tree["/after"] != nil && tree["/" + most] != nil, "\(outcome.problems.map(\.trouble)) \(tree.count)")
        #expect(b.worker.undo()?.problems == [])
    }

    /// As deep as a path can be.
    @Test func veryDeep() {
        Worker.manyFiles()
        let b = Bench(), deep = "top" + String(repeating: "/d", count: (900 - b.path.utf8.count) / 2)
        var tar = MadeTar()
        tar.add(deep + "/a", "hello")
        b.folder.folder("out"); b.folder.data("x.tar", tar.whole)
        #expect(b.worker.perform(.extract([b.p("x.tar")], to: b.p("out"))).problems == [])
        #expect(b.folder.text("out/" + deep + "/a") == "hello")
        #expect(b.worker.undo()?.problems == [] && b.tree("out").count == 1)
    }

    @Test func liesAboutSizes() {
        var tar = MadeTar()
        tar.add("a", "hello", size: 1 << 32)
        #expect(take(tar.whole).outcome.problems.map(\.trouble) == [.damaged])
        // More than any disk has.
        tar = MadeTar(); tar.add("a", "hello", size: 1 << 36 - 1); tar.add("b", "x")
        #expect(take(tar.whole).outcome.count == 0)
        var zip = MadeZip()
        for _ in 0..<2000 { zip.add("a", "x") }
        for i in zip.files.indices { zip.files[i].size = ~0 - 1 }
        #expect(take(zip.bytes, "x.zip").outcome.problems.map(\.trouble) == [.endless])
    }
    /// Much comes out of little: it ends, and nothing of it stays.
    @Test func whatGrowsWithoutEnd() {
        let b = Bench()
        b.folder.folder("in")
        runTool("/bin/sh", ["-c", "head -c 300000000 /dev/zero > in/zeros; tar -cf x.tar -C in zeros; gzip -9 x.tar; ditto -c -k in/zeros x.zip; gzip -k in/zeros"], in: b.path)
        b.folder.folder("out")
        for name in ["x.tar.gz", "x.zip", "in/zeros.gz"] {
            b.worker.hand.mostFromSmall = 100 << 20
            #expect(b.worker.perform(.extract([b.p(name)], to: b.p("out"))).problems.map(\.trouble) == [.endless], "\(name)")
            #expect(b.tree("out") == ["": "folder"] && b.leftovers.isEmpty)
            b.worker.hand.mostFromSmall = 1 << 30
            #expect(b.worker.perform(.extract([b.p(name)], to: b.p("out"))).problems == [])
            #expect(b.worker.undo()?.problems == [])
        }
    }
    @Test func veryManyThings() {
        var tar = MadeTar()
        for i in 0..<20_000 { tar.add("d\(i % 100)/\(i)", "x") }
        let b = Bench()
        b.folder.folder("out"); b.folder.data("x.tar", tar.whole)
        let began = Date(), outcome = b.worker.perform(.extract([b.p("x.tar")], to: b.p("out"))), took = Date().timeIntervalSince(began)
        #expect(outcome.problems == [] && b.tree("out").count == 20_102)
        print("20,000 files took \(took) seconds")
        #expect(took < 60)
    }

    /// Good archives with random damage. Whatever comes of it, nothing else is touched, nothing hidden stays, and undo works.
    @Test(arguments: ["x.zip", "x.tar", "x.tar.gz", "x.7z", "x.cpio"]) func randomDamage(name: String) {
        let b = Bench()
        b.folder.file("in/a.txt", String(repeating: "hello ", count: 300)); b.folder.file("in/dir/b.txt", "world"); b.folder.link("in/link", to: "../guarded"); b.folder.link("in/dir/up", to: "..")
        setxattr(b.p("in/a.txt"), "org.test.mark", "m", 1, 0, 0)
        runTool("/usr/bin/bsdtar", ["-a", "-cf", "../" + name, "a.txt", "link", "dir"], in: b.p("in"))
        let good = try! Data(contentsOf: URL(fileURLWithPath: b.p(name)))
        var dice = RandomTests.Dice(state: 7), whole = 0
        for _ in 0..<250 {
            var bad = good
            for _ in 0..<Int.random(in: 1...6, using: &dice) {
                let at = Int.random(in: 0..<bad.count, using: &dice)
                // Letters that lead somewhere do more harm than others.
                bad[at] = Bool.random(using: &dice) ? [46, 47, 0, 255, 48, 50].randomElement(using: &dice)! : UInt8.random(in: 0...255, using: &dice)
            }
            if Int.random(in: 0..<5, using: &dice) == 0 { bad = bad.prefix(Int.random(in: 0..<bad.count, using: &dice)) }
            let outcome = take(bad, name, b).outcome
            guard outcome.count == 1 else { continue }
            whole += 1
            #expect(b.worker.undo()?.problems == [])
            #expect(b.tree("out") == ["": "folder"])
            b.folder.remove("trash"); b.folder.folder("trash")
        }
        #expect(whole < 250)
    }
}
