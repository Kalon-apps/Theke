import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// Names that change places, when something goes wrong in the middle. No name may be lost: the files would stay hidden under one that nobody knows.
@Suite(.serialized) struct RenameManyTroubleTests {
    static func names(_ path: String) -> [String] { ((try? Folder(path).names()) ?? []).filter { !$0.hasPrefix("._") && $0 != ".DS_Store" }.sorted() }
    static func write(_ path: String, _ text: String) { try! Data(text.utf8).write(to: URL(fileURLWithPath: path)) }
    /// a and b in the folder `d` are to change names, and the program ends when one of them stands aside.
    static func endInTheMiddle(_ b: Bench, _ d: String) {
        for step in 1...30 {
            for n in names(d) { unlink(d + "/" + n) }
            for n in ["a", "b"] { write(d + "/" + n, "was \(n)") }
            _ = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", "rename", "-", b.path, d + "/a", "b", d + "/b", "a"])
            if names(d).contains(where: { $0.hasPrefix(".test-aside") }) { return }
            _ = Bench.worker(b.p("notes"), b.trash, b.path).recover()
        }
        Issue.record("nothing ever stood aside")
    }

    @Test func theFolderGotAnotherNameBeforeTheNextStart() {
        let b = Bench()
        b.folder.folder("in")
        Self.endInTheMiddle(b, b.p("in"))
        rename(b.p("in"), b.p("in2"))
        _ = Bench.worker(b.p("notes"), b.trash, b.path).recover()
        #expect(Self.names(b.p("in2")) == ["a", "b"] && b.folder.text("in2/a") == "was a", "\(Self.names(b.p("in2")))")
    }
    /// Another program saves a file under an old name, and one of the new names is taken as well.
    @Test func anOldNameIsTakenWhileTheyGoBack() {
        let b = Bench(), old = b.p("in/a"), new = b.p("in/x")
        for n in ["a", "b", "c"] { b.folder.file("in/" + n, "was " + n) }
        nonisolated(unsafe) var n = 0
        b.worker.hand.beforeChange = { what in
            guard what == "rename" else { return }
            n += 1
            if n == 5 { for path in [old, new] { Self.write(path, "late") } }
        }
        let o = b.worker.perform(.renameMany([Renaming(b.p("in/a"), to: "b"), Renaming(b.p("in/b"), to: "a"), Renaming(b.p("in/c"), to: "x")]))
        #expect(o.count == 0 && o.problems.count == 1, "\(o)")
        #expect(Self.names(b.p("in")) == ["a", "a 2", "b", "c", "x"] && b.folder.text("in/a 2") == "was a" && b.folder.text("in/b") == "was b" && b.folder.text("in/a") == "late", "\(Self.names(b.p("in")))")
    }
}

@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct RenameManyDiskTests {
    private func names(_ path: String) -> [String] { RenameManyTroubleTests.names(path) }

    /// Pulled out before each of the steps, in the change and in its undo.
    @Test(arguments: [false, true]) func theDiskIsPulledOut(whileUndone: Bool) {
        for step in 3...8 {
            let b = Bench(), disk = SmallDisk(b, "APFS"), d = disk.path + "/d"
            mkdir(d, 0o755)
            for n in ["a", "b", "c"] { RenameManyTroubleTests.write(d + "/" + n, "was \(n)") }
            func change() -> Outcome { b.worker.perform(.renameMany([Renaming(d + "/a", to: "b"), Renaming(d + "/b", to: "c"), Renaming(d + "/c", to: "a")])) }
            if whileUndone { #expect(change().problems == []) }
            nonisolated(unsafe) var n = 0
            b.worker.hand.beforeChange = { if $0 == "rename" { n += 1; if n == step { disk.takeAway(force: true) } } }
            let o = whileUndone ? b.worker.undo() : change()
            b.worker.hand.beforeChange = nil
            #expect(o?.problems.map(\.trouble) == [.diskGone] && o?.count == 0, "step \(step): \(String(describing: o))")
            // A start without the disk changes nothing.
            _ = Bench.worker(b.p("notes"), b.trash, b.path).recover()
            let again = SmallDisk(image: b.p("disk.dmg"), at: disk.path)
            defer { again.takeAway(force: true) }
            // What the pulled disk had not kept is not our doing, but no name may be lost.
            _ = b.worker.recover()
            #expect(names(d) == ["a", "b", "c"], "step \(step): \(names(d))")
            let text = FileManager.default.contents(atPath: d + "/b").map { String(decoding: $0, as: UTF8.self) }
            #expect(text == (whileUndone ? "was a" : "was b"), "step \(step): \(text ?? "nil")")
            if whileUndone { #expect(b.worker.undo()?.problems == [] && FileManager.default.contents(atPath: d + "/b") == Data("was b".utf8)) } else { #expect(!b.worker.canUndo) }
        }
    }
    @Test func theProgramEndedAndTheDiskIsAwayAtTheNextStart() {
        let b = Bench(), disk = SmallDisk(b, "APFS"), d = disk.path + "/d"
        mkdir(d, 0o755)
        RenameManyTroubleTests.endInTheMiddle(b, d)
        disk.takeAway()
        _ = Bench.worker(b.p("notes"), b.trash, b.path).recover()
        let again = SmallDisk(image: b.p("disk.dmg"), at: disk.path)
        defer { again.takeAway() }
        _ = Bench.worker(b.p("notes"), b.trash, b.path).recover()
        #expect(names(d) == ["a", "b"], "\(names(d))")
    }

    static let ways = ["copy-in", "move-in", "move-out", "move-inside", "gather", "tags", "lock", "compress", "extract", "putBack", "rename", "undo-move-in", "undo-rename"]
    /// Every change on a disk without the abilities of a Mac disk, ended before each of its steps. Empty files are among them: such a disk can't tell one from another.
    @Test(arguments: ["ExFAT", "MS-DOS FAT32"], ways) func endedBeforeEveryStep(system: String, way: String) {
        func tree(_ path: String) -> [String: String] {
            Bench.tree(path).filter { !$0.key.contains("/._") && !$0.key.contains("/.DS_Store") && !$0.key.hasPrefix("/.fseventsd") }.mapValues { $0.hasPrefix("file") ? $0.split(separator: " ", omittingEmptySubsequences: false).dropLast(2).joined(separator: " ") : $0 }
        }
        let b = Bench(), disk = SmallDisk(b, system, megabytes: 60), d = disk.path, out = d + "/out"
        defer { disk.takeAway(force: true) }
        for step in 1...300 {
            for old in ["in", "disk/d", "disk/out", "trash", "disk/trash", ".Trash", "notes", "other notes"] where access(b.p(old), F_OK) == 0 { b.folder.remove(old) }
            b.folder.folder("trash"); b.folder.folder("disk/trash"); b.folder.folder("disk/out")
            for base in ["in", "disk/d"] {
                b.folder.file(base + "/a.txt", base + " a"); b.folder.file(base + "/e", ""); b.folder.file(base + "/dir/b.txt", base + " b"); b.folder.file(base + "/dir/e2", ""); b.folder.file(base + "/dir/deep/c", base + " c")
            }
            let all = [b.p("in/a.txt"), b.p("in/e"), b.p("in/dir")], own = [d + "/d/a.txt", d + "/d/e", d + "/d/dir"]
            if way == "extract" { _ = Bench.worker(b.p("other notes"), b.trash, b.path).perform(.compress([all[0], all[2]], to: b.p("in/z.zip"), .zip)) }
            if way == "undo-move-in" { _ = b.worker.perform(.move(all, to: out)) }
            func look() -> [[String: String]] { [tree(b.p("in")), tree(d + "/d"), tree(out)] }
            let origin = look()
            if way == "undo-rename" { #expect(b.worker.perform(.renameMany([Renaming(own[0], to: "e"), Renaming(own[1], to: "dir"), Renaming(own[2], to: "a.txt")])).problems == []) }
            let words: [String]
            switch way {
            case "copy-in": words = ["copy", "replace", out] + all
            case "move-in": words = ["move", "replace", out] + all
            case "move-out": words = ["move", "replace", b.folder.folder("in/new")] + own
            case "move-inside": words = ["move", "replace", out] + own
            case "gather": words = ["gather", "-", d + "/d"] + own
            case "tags", "lock": words = [way, "-", out] + own
            case "compress": words = ["compress", "zip", out] + own
            case "extract": words = ["extract", "-", out, b.p("in/z.zip")]
            case "putBack":
                b.folder.file(".Trash/x", "xx"); b.folder.file(".Trash/y", "")
                words = ["putBack", "-", out, b.p(".Trash/x"), out + "/gone/x", b.p(".Trash/y"), d + "/d/y"]
            case "rename": words = ["rename", "-", out, own[0], "e", own[1], "dir", own[2], "a.txt"]
            default: words = ["undo", "-", out, out]
            }
            let start = look(), ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)"] + words), again = Bench.worker(b.p("notes"), b.trash, b.path)
            _ = again.recover()
            let now = look(), texts = (now + [tree(b.p("trash")), tree(d + "/trash"), tree(b.p(".Trash"))]).flatMap(\.values), place = "\(system), \(way), step \(step)"
            for text in ["in a", "in b", "in c", "disk/d a", "disk/d b", "disk/d c"] { #expect(texts.contains("file " + text), "\(place): \(text) is gone") }
            #expect(texts.filter { $0 == "file " }.count >= 4, "\(place): an empty file is gone")
            #expect(b.leftovers.isEmpty, "\(place): \(b.leftovers)")
            if way == "undo-rename" { #expect(now == start || now == origin, "\(place): \(now[1])") }
            if !way.hasPrefix("undo") {
                if again.canUndo { let o = again.undo(); #expect(o?.problems == [], "\(place): \(String(describing: o))") }
                #expect(look() == start, "\(place): \(look())")
            }
            for path in own { chflags(path, 0) }
            if ended != nil { return #expect(step > 3, "\(place)") }
        }
        Issue.record("it never came to an end")
    }
}
