import Archives
import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// Compressing and extracting. What the archives module reads and writes is tested with it; here it is what becomes of the files.
@Suite struct ArchivingTests {
    private func ok(_ o: Outcome?, _ place: SourceLocation = #_sourceLocation) { #expect(o?.problems == [] && o?.count == 1, "\(String(describing: o))", sourceLocation: place) }
    static func set(_ path: String, _ name: String, _ value: String) { setxattr(path, name, value, value.utf8.count, 0, XATTR_NOFOLLOW) }
    static func get(_ path: String, _ name: String) -> String? {
        let size = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard size >= 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        getxattr(path, name, &bytes, size, 0, XATTR_NOFOLLOW)
        return String(decoding: bytes, as: UTF8.self)
    }
    /// A folder with everything in it that an archive can hold.
    static func fill(_ b: Bench) {
        b.folder.file("in/dir/a.txt", "hello", changed: 1_600_000_001); b.folder.file("in/dir/empty", changed: 1_500_000_000); b.folder.file("in/dir/ä ö 日本.txt", "umlaut", changed: 1_600_000_000)
        b.folder.file("in/dir/run.sh", "#!/bin/sh"); b.folder.mode("in/dir/run.sh", 0o755); b.folder.file("in/dir/closed", "c"); b.folder.mode("in/dir/closed", 0o400)
        b.folder.link("in/dir/link", to: "a.txt"); b.folder.link("in/dir/nowhere", to: "/no/where"); b.folder.folder("in/dir/deep/er/empty"); b.folder.file("in/dir/deep/long", String(repeating: "0123456789", count: 300_000))
        b.folder.file("in/dir/line\nbreak", "l")
        set(b.p("in/dir/a.txt"), "org.test.mark", "marked"); set(b.p("in/dir/a.txt"), "com.apple.ResourceFork", "resources"); set(b.p("in/dir/deep"), "com.apple.metadata:_kMDItemUserTags", "red")
        b.folder.file("in/dir/shut/inside", "s"); b.folder.mode("in/dir/shut", 0o555)
        for (i, name) in (Array(dates(b.p("in/dir")).keys).sorted { $0 > $1 }).enumerated() { date(b.p("in/dir/" + name), 1_400_000_000 + i * 86_400) }
    }
    static func differences(_ a: [String: String], _ b: [String: String]) -> [String] {
        Set(a.keys).union(b.keys).filter { a[$0] != b[$0] }.sorted().map { "\($0): \((a[$0] ?? "nothing").suffix(60)) instead of \((b[$0] ?? "nothing").suffix(60))" }
    }
    private func isTheSame(_ a: [String: String], _ b: [String: String], _ dates: [String: Int], _ others: [String: Int], _ place: SourceLocation = #_sourceLocation) {
        let wrong = ArchivingTests.differences(a, b) + dates.filter { others[$0.key] != $0.value }.map { "\($0.key): \($0.value) instead of \(others[$0.key] ?? 0)" }.sorted()
        #expect(wrong == [], "\(wrong.joined(separator: "; "))", sourceLocation: place)
    }
    static func date(_ path: String, _ time: Int) {
        let t = [timespec(tv_sec: time, tv_nsec: 0), timespec(tv_sec: time, tv_nsec: 0)]
        utimensat(AT_FDCWD, path, t, AT_SYMLINK_NOFOLLOW)
    }
    static func dates(_ path: String) -> [String: Int] {
        var all: [String: Int] = [:]
        for name in FileManager.default.enumerator(atPath: path)!.compactMap({ $0 as? String }) + [""] { var s = stat(); lstat(path + "/" + name, &s); all[name] = s.st_mtimespec.tv_sec }
        return all
    }

    @Test(arguments: ArchiveKind.allCases) func whatComesOutIsWhatWentIn(kind: ArchiveKind) {
        let b = Bench(), name = "dir." + kind.rawValue
        defer { for f in ["in/dir/shut", "in/dir 2/shut"] { chmod(b.p(f), 0o755) } }
        ArchivingTests.fill(b)
        // The oldest place for a date in a zip knows only every second one.
        ArchivingTests.date(b.p("in/dir/a.txt"), 1_600_000_001)
        let start = b.tree("in/dir"), dates = ArchivingTests.dates(b.p("in/dir"))
        let made = b.worker.perform(.compress([b.p("in/dir")], to: b.p("in/" + name), kind))
        ok(made)
        #expect(made.results == [b.p("in/" + name)] && b.leftovers.isEmpty)
        #expect(b.tree("in/dir") == start)
        let out = b.worker.perform(.extract([b.p("in/" + name)], to: b.p("in")))
        ok(out)
        // The name is taken by what it was made from.
        #expect(out.results == [b.p("in/dir 2")] && b.leftovers.isEmpty)
        isTheSame(b.tree("in/dir 2"), start, ArchivingTests.dates(b.p("in/dir 2")), dates)
        #expect(ArchivingTests.get(b.p("in/dir 2/a.txt"), "org.test.mark") == "marked" && ArchivingTests.get(b.p("in/dir 2/a.txt"), "com.apple.ResourceFork") == "resources")
        #expect(ArchivingTests.get(b.p("in/dir 2/deep"), "com.apple.metadata:_kMDItemUserTags") == "red")
        ok(b.worker.undo()); ok(b.worker.undo())
        #expect(b.tree("in").keys.filter { $0.dropFirst().contains("/") == false }.sorted() == ["", "/dir"])
        ok(b.worker.redo()); ok(b.worker.redo())
        #expect(b.tree("in/dir 2") == start)
    }

    @Test func oneThingComesOutAsItIsAndSeveralInAFolder() {
        let b = Bench()
        b.folder.file("in/a.txt", "a"); b.folder.file("in/b.txt", "b"); b.folder.file("in/c/.DS_Store", "x"); b.folder.folder("out")
        ok(b.worker.perform(.compress([b.p("in/a.txt")], to: b.p("in/a.txt.zip"), .zip)))
        ok(b.worker.perform(.compress([b.p("in/a.txt"), b.p("in/b.txt"), b.p("in/c")], to: b.p("in/Archive.zip"), .zip)))
        #expect(b.worker.perform(.extract([b.p("in/a.txt.zip"), b.p("in/Archive.zip")], to: b.p("out"))).results == [b.p("out/a.txt"), b.p("out/Archive")])
        #expect(b.tree("out").keys.sorted() == ["", "/Archive", "/Archive/a.txt", "/Archive/b.txt", "/Archive/c", "/a.txt"])
        ok(b.worker.perform(.extract([b.p("in/Archive.zip")], to: b.p("out"))))
        #expect(b.folder.text("out/Archive 2/b.txt") == "b")
        // One that nobody would see comes in a folder, too.
        b.folder.file("in/.hidden", "h")
        ok(b.worker.perform(.compress([b.p("in/.hidden")], to: b.p("in/h.zip"), .zip))); ok(b.worker.perform(.extract([b.p("in/h.zip")], to: b.p("out"))))
        #expect(b.folder.text("out/h/.hidden") == "h")
    }

    @Test func nothingThatIsThereIsWrittenOver() {
        let b = Bench()
        b.folder.file("in/a.txt", "a"); b.folder.file("in/a.txt.zip", "mine")
        let made = b.worker.perform(.compress([b.p("in/a.txt")], to: b.p("in/a.txt.zip"), .zip))
        #expect(made.results == [b.p("in/a.txt 2.zip")] && b.folder.text("in/a.txt.zip") == "mine")
        let out = b.worker.perform(.extract(made.results, to: b.p("in")))
        #expect(out.results == [b.p("in/a 2.txt")] && b.folder.text("in/a.txt") == "a")
    }

    /// Finds of a search can have the same name.
    @Test func thingsOfTheSameNameFromDifferentFolders() {
        let b = Bench()
        b.folder.file("in/x/a.txt", "1"); b.folder.file("in/y/A.txt", "2"); b.folder.folder("out")
        ok(b.worker.perform(.compress([b.p("in/x/a.txt"), b.p("in/y/A.txt")], to: b.p("in/Archive.zip"), .zip)))
        ok(b.worker.perform(.extract([b.p("in/Archive.zip")], to: b.p("out"))))
        #expect(b.folder.text("out/Archive/a.txt") == "1" && b.folder.text("out/Archive/A 2.txt") == "2")
    }

    @Test func onlyWhatWasChosen() {
        let b = Bench()
        ArchivingTests.fill(b)
        b.folder.mode("in/dir/shut", 0o755)
        for kind in ArchiveKind.allCases {
            let zip = b.p("in/x." + kind.rawValue)
            ok(b.worker.perform(.compress([b.p("in/dir")], to: zip, kind)))
            b.folder.folder("out")
            #expect(b.worker.perform(.extract([zip], to: b.p("out"), only: ["dir/a.txt"])).results == [b.p("out/a.txt")])
            #expect(ArchivingTests.get(b.p("out/a.txt"), "org.test.mark") == "marked")
            #expect(b.worker.perform(.extract([zip], to: b.p("out"), only: ["dir/deep"])).results == [b.p("out/deep")])
            #expect(b.tree("out/deep").keys.sorted() == ["", "/er", "/er/empty", "/long"])
            #expect(b.worker.perform(.extract([zip], to: b.p("out"), only: ["dir/deep/er", "dir/run.sh"])).results == [b.p("out/x")])
            #expect(b.tree("out/x").keys.sorted() == ["", "/er", "/er/empty", "/run.sh"])
            #expect(b.worker.perform(.extract([zip], to: b.p("out"), only: ["nothing"])).problems.map(\.trouble) == [.nothingInside])
            b.folder.remove("out")
        }
    }

    /// Both ways with the programs that come with macOS, which the Finder uses too.
    @Test func theFinderAndThisUnderstandEachOther() {
        let b = Bench()
        ArchivingTests.fill(b)
        b.folder.mode("in/dir/shut", 0o755)
        let start = b.tree("in/dir"), dates = ArchivingTests.dates(b.p("in/dir"))
        ok(b.worker.perform(.compress([b.p("in/dir")], to: b.p("ours.zip"), .zip))); ok(b.worker.perform(.compress([b.p("in/dir")], to: b.p("ours.tar.gz"), .tarGz)))
        b.folder.folder("a"); b.folder.folder("b"); b.folder.folder("c")
        runTool("/usr/bin/ditto", ["-x", "-k", "ours.zip", "a"], in: b.path); runTool("/usr/bin/bsdtar", ["-xf", "ours.tar.gz", "-C", "b"], in: b.path)
        for folder in ["a", "b"] {
            // ditto forgets the dates of links and folders, also with its own archives. Those of files stand in `tree`.
            isTheSame(b.tree(folder + "/dir"), start, folder == "a" ? [:] : ArchivingTests.dates(b.p(folder + "/dir")), dates)
            #expect(ArchivingTests.get(b.p(folder + "/dir/a.txt"), "org.test.mark") == "marked" && ArchivingTests.get(b.p(folder + "/dir/a.txt"), "com.apple.ResourceFork") == "resources")
            #expect(ArchivingTests.get(b.p(folder + "/dir/deep"), "com.apple.metadata:_kMDItemUserTags") == "red")
        }
        runTool("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", "in/dir", "theirs.zip"], in: b.path)
        runTool("/usr/bin/ditto", ["-c", "-k", "--keepParent", "in/dir", "beside.zip"], in: b.path)
        runTool("/usr/bin/bsdtar", ["-cJf", "theirs.tar.xz", "-C", "in", "dir"], in: b.path)
        for name in ["theirs.zip", "beside.zip", "theirs.tar.xz"] {
            let o = b.worker.perform(.extract([b.p(name)], to: b.p("c")))
            ok(o)
            isTheSame(Bench.tree(o.results[0]), start, ArchivingTests.dates(o.results[0]), dates)
            #expect(ArchivingTests.get(o.results[0] + "/a.txt", "org.test.mark") == "marked" && ArchivingTests.get(o.results[0] + "/a.txt", "com.apple.ResourceFork") == "resources")
        }
    }

    /// What was downloaded stays marked as that, also what comes out of it, so that macOS asks before a program in it is started.
    @Test func theMarkOfADownloadGoesOn() {
        let b = Bench(), mark = "0083;5f5e1000;Safari;"
        b.folder.file("in/dir/a.command", "x"); b.folder.folder("out")
        ok(b.worker.perform(.compress([b.p("in/dir")], to: b.p("x.zip"), .zip)))
        #expect(ArchivingTests.get(b.p("x.zip"), "com.apple.quarantine") == nil)
        ArchivingTests.set(b.p("x.zip"), "com.apple.quarantine", mark)
        ok(b.worker.perform(.extract([b.p("x.zip")], to: b.p("out"))))
        for path in ["out/dir", "out/dir/a.command"] { #expect(ArchivingTests.get(b.p(path), "com.apple.quarantine")?.hasPrefix("0083;5f5e1000;Safari") == true, "\(path)") }
        // The archive can't say that itself, nor take it away.
        var tar = MadeTar()
        let lie = MarksMaker.pack(["com.apple.quarantine": "0000;0;x;", "org.test.mark": "m"])
        tar.add("._b", lie); tar.add("b", "b"); tar.add("._c", lie); tar.add("d", "d")
        b.folder.data("y.tar", tar.whole)
        ok(b.worker.perform(.extract([b.p("y.tar")], to: b.p("out"))))
        #expect(ArchivingTests.get(b.p("out/y/b"), "com.apple.quarantine") == nil && ArchivingTests.get(b.p("out/y/b"), "org.test.mark") == "m")
        // A note about something that never came stays a file.
        #expect(b.tree("out/y").keys.sorted() == ["", "/b", "/d"] && access(b.p("out/y/._c"), F_OK) == 0)
    }

    @Test func aPassword() {
        let b = Bench()
        b.folder.file("in/a.txt", "hello"); b.folder.folder("out")
        runTool("/usr/bin/zip", ["-q", "-P", "right", "x.zip", "a.txt"], in: b.p("in"))
        let zip = [b.p("in/x.zip")]
        #expect(b.worker.perform(.extract(zip, to: b.p("out"))).problems.map(\.trouble) == [.password(isWrong: false)])
        #expect(b.worker.perform(.extract(zip, to: b.p("out"), password: "wrong")).problems.map(\.trouble) == [.password(isWrong: true)])
        #expect(b.tree("out") == ["": "folder"] && b.leftovers.isEmpty && !b.worker.canUndo)
        ok(b.worker.perform(.extract(zip, to: b.p("out"), password: "right")))
        #expect(b.folder.text("out/a.txt") == "hello")
        // It stands nowhere.
        #expect(!Bench.tree(b.p("notes")).values.contains { $0.contains("right") })
    }

    @Test func whatCantBeDoneSaysWhy() {
        let b = Bench()
        b.folder.file("in/a.txt", "just a text"); b.folder.folder("out"); b.folder.data("in/empty.zip", MadeZip().bytes); b.folder.file("in/dir/x")
        func trouble(_ change: Change) -> [Trouble] { b.worker.perform(change).problems.map(\.trouble) }
        #expect(trouble(.extract([b.p("in/a.txt")], to: b.p("out"))) == [.noArchive])
        #expect(trouble(.extract([b.p("in/empty.zip")], to: b.p("out"))) == [.nothingInside])
        #expect(trouble(.extract([b.p("in/dir")], to: b.p("out"))) == [.noArchive])
        #expect(trouble(.extract([b.p("in/gone.zip")], to: b.p("out"))) == [.notThere])
        #expect(trouble(.extract([b.p("in/empty.zip")], to: b.p("gone"))) == [.notThere])
        #expect(trouble(.compress([b.p("in")], to: b.p("in/dir/x.zip"), .zip)) == [.intoItself])
        #expect(trouble(.compress([b.p("in/gone")], to: b.p("out/x.zip"), .zip)) == [.notThere])
        #expect(trouble(.compress([b.p("in/a.txt")], to: b.p("out/x:y.zip"), .zip)) == [.colon])
        b.folder.mode("out", 0o555)
        defer { b.folder.mode("out", 0o755) }
        #expect(trouble(.compress([b.p("in/a.txt")], to: b.p("out/x.zip"), .zip)) == [.noPermission])
        #expect(b.tree("out") == ["": "folder"] && b.leftovers.isEmpty && !b.worker.canUndo)
    }

    @Test func onePartThatCantBeInAnArchiveIsSaid() {
        let b = Bench()
        b.folder.file("in/dir/a", "a"); b.folder.pipe("in/dir/pipe"); b.folder.folder("out")
        let made = b.worker.perform(.compress([b.p("in/dir")], to: b.p("out/dir.zip"), .zip))
        #expect(made.count == 1 && made.problems == [.init(name: "pipe", trouble: .special("pipe"))])
        // One that can't be read ends it, since the archive would only look whole.
        b.folder.mode("in/dir/a", 0)
        let not = b.worker.perform(.compress([b.p("in/dir")], to: b.p("out/x.zip"), .zip))
        #expect(not.count == 0 && not.problems == [.init(name: "dir/a", trouble: .noPermission)])
        #expect(b.tree("out").count == 2 && b.leftovers.isEmpty)
    }

    @Test func aLinkToAnArchiveWorksToo() {
        let b = Bench()
        b.folder.file("in/a.txt", "a"); b.folder.folder("out")
        ok(b.worker.perform(.compress([b.p("in/a.txt")], to: b.p("in/x.zip"), .zip)))
        b.folder.link("link.zip", to: "in/x.zip")
        ok(b.worker.perform(.extract([b.p("link.zip")], to: b.p("out"))))
        #expect(b.folder.text("out/a.txt") == "a")
    }

    @Test func stoppedNothingIsLeft() {
        let b = Bench()
        ArchivingTests.fill(b)
        b.folder.mode("in/dir/shut", 0o755)
        ok(b.worker.perform(.compress([b.p("in/dir")], to: b.p("x.tar.gz"), .tarGz)))
        let start = b.tree("")
        for change in [Change.compress([b.p("in/dir")], to: b.p("y.zip"), .zip), .extract([b.p("x.tar.gz")], to: b.path)] {
            for after in 1...200 {
                var asked = 0
                let o = b.worker.perform(change, goOn: { asked += 1; return asked < after })
                if !o.isStopped { #expect(after > 5); ok(b.worker.undo()); break }
                #expect(b.leftovers.isEmpty && o.count == 0)
                #expect(b.tree("").filter { !$0.key.hasPrefix("/notes") && !$0.key.hasPrefix("/trash") } == start.filter { !$0.key.hasPrefix("/notes") && !$0.key.hasPrefix("/trash") }, "after \(after)")
            }
        }
    }

    @Test func itSaysHowFarItIs() {
        let b = Bench()
        for i in 0..<20 { b.folder.file("in/dir/\(i)", String(repeating: "\(i)", count: 2_000_000)) }
        for change in [Change.compress([b.p("in/dir")], to: b.p("x.zip"), .zip), .extract([b.p("x.zip")], to: b.p("in"))] {
            var parts: [Double] = []
            ok(b.worker.perform(change, tell: { $0.part.map { parts.append($0) } }))
            #expect(parts == parts.sorted() && parts.allSatisfy { $0 <= 1 })
        }
    }
}
enum MarksMaker { static func pack(_ marks: [String: String]) -> [UInt8] { Marks.pack(marks.sorted { $0.key < $1.key }.map { ($0.key, Array($0.value.utf8)) }) } }
