import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

@Suite struct ChangeTests {
    let b = Bench()
    init() {
        b.folder.file("in/a.txt", "a", changed: 1_600_000_000)
        b.folder.file("in/dir/b.txt", "b", changed: 1_600_000_001)
        b.folder.file("in/dir/deep/c.txt", "c")
        b.folder.link("in/dir/loop", to: "../dir")
        b.folder.link("in/gone", to: "nowhere")
        b.folder.folder("out")
    }
    private func ok(_ o: Outcome?, _ count: Int = 1, _ place: SourceLocation = #_sourceLocation) {
        #expect(o?.problems.isEmpty == true && o?.isStopped == false && o?.count == count, "\(String(describing: o))", sourceLocation: place)
        #expect(b.leftovers.isEmpty, sourceLocation: place)
    }

    @Test func copyMoveRenameTrashAndBack() throws {
        let start = b.tree("in"), all = ["a.txt", "dir", "gone"].map { b.p("in/" + $0) }
        ok(b.worker.perform(.copy(all, to: b.p("out"))), 3)
        #expect(b.tree("in") == start && b.tree("out") == start, "dates, links and modes too")
        ok(b.worker.undo(), 3)
        #expect(b.tree("out") == ["": "folder"] && b.tree("in") == start)
        ok(b.worker.redo(), 3)
        #expect(b.tree("out") == start)
        ok(b.worker.undo(), 3)

        ok(b.worker.perform(.move(all, to: b.p("out"))), 3)
        #expect(b.tree("in") == ["": "folder"] && b.tree("out") == start)
        ok(b.worker.undo(), 3)
        #expect(b.tree("in") == start && b.tree("out") == ["": "folder"])

        let renamed = b.worker.perform(.rename(b.p("in/a.txt"), to: "ä\nb.txt"))
        ok(renamed)
        #expect(renamed.results == [b.p("in/ä\nb.txt")] && b.folder.text("in/ä\nb.txt") == "a")
        ok(b.worker.undo())
        ok(b.worker.perform(.rename(b.p("in/a.txt"), to: "A.txt")))
        #expect(try FileManager.default.contentsOfDirectory(atPath: b.p("in")).contains("A.txt"), "only upper and lower case")
        ok(b.worker.undo())
        #expect(b.tree("in") == start)

        ok(b.worker.perform(.trash(all)), 3)
        #expect(b.tree("in") == ["": "folder"])
        ok(b.worker.undo(), 3)
        #expect(b.tree("in") == start)
        ok(b.worker.perform(.newFolder(in: b.p("in"), name: "new")))
        ok(b.worker.perform(.newFile(in: b.p("in/new"), name: "x")))
        ok(b.worker.undo()); ok(b.worker.undo())
        #expect(b.tree("in") == start)
        #expect(b.worker.canRedo)
    }

    /// "No date" of .NET, the zero of Windows, and a day after 2262: all beyond what nanoseconds since 1970 can count.
    @Test(arguments: [-62_135_596_800, -11_644_473_600, 10_000_000_000]) func datesFarAway(seconds: Int) throws {
        b.folder.file("in/dir/old.txt", "old", changed: seconds)
        b.folder.file("out/dir/old.txt", "new", changed: -seconds)
        ok(b.worker.perform(.copy([b.p("in/dir")], to: b.folder.folder("copies"))))
        _ = try b.worker.hand.isCutShort(try Folder(b.p("out")), "dir", try Folder(b.p("in")), "dir", at: 0)
        ok(b.worker.perform(.trash([b.p("in/dir")])))
        ok(b.worker.undo())
        ok(b.worker.perform(.deleteForGood([b.p("in/dir")])))
    }

    @Test func mergeForAllStillAsksAboutAFolderThatCannotBeMerged() {
        for name in ["from/d/x", "from/a/y", "out/a/b/a/z", "out/d/w"] { b.folder.file(name) }
        var asked: [String] = []
        let o = b.worker.perform(.copy([b.p("from/d"), b.p("out/a/b/a")], to: b.p("out")), ask: { c in
            asked.append((c.target as NSString).lastPathComponent)
            return c.canMerge ? (.merge, true) : (.keepBoth, false)
        })
        #expect(o.problems.isEmpty && asked == ["d", "a"], "\(asked) \(o.problems)")
    }

    @Test func aTakenNameIsNeverOverwritten() throws {
        b.folder.file("out/a.txt", "mine")
        let hand = b.worker.hand, from = try Folder(b.p("in")), to = try Folder(b.p("out"))
        #expect(throws: Trouble.taken) { try hand.relocate(from, "a.txt", to: to, "a.txt") }
        #expect(throws: Trouble.taken) { try hand.renameByReserving(from, "a.txt", to, "a.txt") }
        #expect(throws: Trouble.taken) { try hand.copy(from, "a.txt", to: to, "a.txt", Course()) }
        #expect(throws: Trouble.taken) { try hand.makeFile("a.txt", in: to) }
        try hand.renameByReserving(from, "dir", to, "dir")
        try hand.renameByReserving(from, "gone", to, "gone")
        #expect(b.folder.text("out/a.txt") == "mine" && b.folder.text("out/dir/b.txt") == "b")
        // Taken in the last moment, after the worker has looked.
        let late = b.p("out/late.txt")
        b.folder.file("in/late.txt", "new")
        hand.beforeChange = { what in if what == "rename" { try! Data("late".utf8).write(to: URL(fileURLWithPath: late)) } }
        let o = b.worker.perform(.copy([b.p("in/late.txt")], to: b.p("out")))
        #expect(o.problems == [.init(name: "late.txt", trouble: .taken)] && b.folder.text("out/late.txt") == "late")
        #expect(b.leftovers.isEmpty && !b.worker.canUndo)
    }

    @Test(arguments: [true, false]) func conflicts(isCopy: Bool) throws {
        b.folder.file("out/a.txt", "mine"); b.folder.file("out/dir/b.txt", "mine"); b.folder.file("out/dir/only.txt", "o")
        let paths = [b.p("in/a.txt"), b.p("in/dir")]
        func go(_ answers: Conflict.Answer...) -> Outcome {
            var rest = answers
            return b.worker.perform(isCopy ? .copy(paths, to: b.p("out")) : .move(paths, to: b.p("out")), ask: { _ in (rest.isEmpty ? .stop : rest.removeFirst(), false) })
        }
        func undone(_ place: SourceLocation = #_sourceLocation) {
            #expect(b.worker.undo()?.problems == [], sourceLocation: place)
            #expect(b.tree("in") == start.0 && b.tree("out") == start.1 && b.leftovers.isEmpty, sourceLocation: place)
        }
        let start = (b.tree("in"), b.tree("out"))
        #expect(go(.skip, .skip).skipped == 2)
        #expect(b.tree("in") == start.0 && b.tree("out") == start.1 && !b.worker.canUndo)

        #expect(go(.replace, .replace).count == 2)
        #expect(b.folder.text("out/a.txt") == "a" && b.folder.text("out/dir/only.txt") == nil && b.folder.text("out/dir/deep/c.txt") == "c")
        #expect(b.folder.text("trash/a.txt") == "mine" && b.folder.text("trash/dir/only.txt") == "o")
        undone()

        #expect(go(.keepBoth, .keepBoth).count == 2)
        #expect(b.folder.text("out/a 2.txt") == "a" && b.folder.text("out/dir 2/b.txt") == "b" && b.folder.text("out/a.txt") == "mine")
        undone()

        // a.txt stays, dir is merged, b.txt in it is replaced.
        #expect(go(.skip, .merge, .replace).problems.isEmpty)
        #expect(b.folder.text("out/dir/only.txt") == "o" && b.folder.text("out/dir/b.txt") == "b" && b.folder.text("out/dir/deep/c.txt") == "c" && b.folder.text("out/a.txt") == "mine")
        #expect((b.tree("in")["/dir"] == nil) == !isCopy)
        let end = (b.tree("in"), b.tree("out"))
        undone()
        #expect(b.worker.redo()?.problems == [])
        #expect(b.tree("in") == end.0 && b.tree("out") == end.1 && b.leftovers.isEmpty)
        undone()
    }

    /// "ä" can be stored as one letter or as two. Files from other programs are often named in the other way.
    @Test func theSpellingOfANameStays() throws {
        let one = "\u{e4}", two = "a\u{308}"
        func bytes(_ folder: String) throws -> [[UInt8]] { try Folder(b.p(folder)).names().map { Array($0.utf8) } }
        mkdir(b.p("s"), 0o755); close(open(b.p("s/") + one, O_CREAT | O_WRONLY, 0o644))
        ok(b.worker.perform(.copy([b.p("s/") + two], to: b.p("out"))))
        #expect(try bytes("out") == [Array(one.utf8)])
        ok(b.worker.undo())
        ok(b.worker.perform(.trash([b.p("s/") + two]))); ok(b.worker.undo())
        #expect(try bytes("s") == [Array(one.utf8)])
        ok(b.worker.perform(.rename(b.p("s/") + one, to: two)))
        #expect(try bytes("s") == [Array(two.utf8)])
        ok(b.worker.undo())
        #expect(try bytes("s") == [Array(one.utf8)])
        // The one that is replaced comes back as it was written.
        mkdir(b.p("t"), 0o755); close(open(b.p("t/") + two, O_CREAT | O_WRONLY, 0o644))
        for change in [Change.copy([b.p("s/") + one], to: b.p("t")), .move([b.p("s/") + one], to: b.p("t"))] {
            ok(b.worker.perform(change, ask: { _ in (.replace, false) })); ok(b.worker.undo())
            #expect(try bytes("t") == [Array(two.utf8)] && bytes("s") == [Array(one.utf8)])
        }
    }

    @Test func oneAnswerForAll() {
        for n in 1...5 { b.folder.file("in/n\(n)", "new"); b.folder.file("out/n\(n)", "old") }
        var asked = 0
        let o = b.worker.perform(.copy((1...5).map { b.p("in/n\($0)") }, to: b.p("out")), ask: { _ in asked += 1; return (.replace, true) })
        #expect(asked == 1 && o.count == 5 && b.folder.text("out/n5") == "new")
    }

    @Test func namesForCopies() {
        #expect(b.worker.perform(.copy([b.p("in/a.txt")], to: b.p("in"))).results == [b.p("in/a copy.txt")])
        #expect(b.worker.perform(.copy([b.p("in/a.txt")], to: b.p("in"))).results == [b.p("in/a copy 2.txt")])
        #expect(Names.next("x.tar.gz", isFolder: false, isCopy: false, 1) == "x 2.tar.gz")
        #expect(Names.next(".hidden", isFolder: false, isCopy: true, 1) == ".hidden copy")
        #expect(Names.next("v1.2", isFolder: true, isCopy: true, 3) == "v1.2 copy 3")
        #expect(Names.next("Tool.app", isFolder: true, isCopy: true, 1) == "Tool copy.app")
        #expect(Names.next("Mr. Smith goes", isFolder: false, isCopy: true, 1) == "Mr. Smith goes copy")
        let long = Names.next(String(repeating: "ü", count: 125) + ".jpeg", isFolder: false, isCopy: true, 12)
        #expect(long.utf16.count <= 255 && long.hasSuffix("ü copy 12.jpeg"))
    }

    @Test func whatIsRefused() throws {
        #expect(b.worker.perform(.move([b.p("in")], to: b.p("in/dir"))).problems.first?.trouble == .intoItself)
        #expect(b.worker.perform(.copy([b.p("in")], to: b.p("in"))).problems.first?.trouble == .intoItself)
        b.folder.link("shortcut", to: b.p("in/dir/deep"))
        #expect(b.worker.perform(.move([b.p("in/dir")], to: b.p("shortcut"))).problems.first?.trouble == .intoItself, "also through a link")
        #expect(b.worker.perform(.move([b.p("in/a.txt")], to: b.p("in"))).skipped == 1)
        for bad in ["", ".", "..", "a/b", "a\0b"] { #expect(b.worker.perform(.rename(b.p("in/a.txt"), to: bad)).problems.first?.trouble == (bad.contains("/") ? .slash : .badName)) }
        #expect(b.worker.perform(.rename(b.p("in/a.txt"), to: String(repeating: "x", count: 256))).problems.first?.trouble == .tooLong)
        ok(b.worker.perform(.rename(b.p("in/a.txt"), to: String(repeating: "x", count: 255))))
        ok(b.worker.undo())
        #expect(b.worker.perform(.trash([b.p("in/nothing")])).problems.first?.trouble == .notThere)
        #expect(b.worker.perform(.rename(b.p("in/a.txt"), to: "dir")).problems.first?.trouble == .taken)
        b.folder.pipe("in/pipe")
        #expect(b.worker.perform(.copy([b.p("in")], to: b.p("out"))).problems == [.init(name: "in/pipe", trouble: .special("pipe"))])
        #expect(b.tree("out") == ["": "folder"] && b.leftovers.isEmpty)
        #expect(!b.worker.canUndo, "what did not happen can't be undone")
        b.folder.file("in/dir/dir", "inner")
        let inner = b.worker.perform(.move([b.p("in/dir/dir")], to: b.p("in")), ask: { c in (c.canReplace || c.canMerge ? .stop : .replace, false) })
        #expect(inner.problems.first?.trouble == .cannotReplace && b.folder.text("in/dir/dir") == "inner", "a folder can't make room for what is inside of it")
        // Outside of the test's folder, and the places of macOS.
        let other = TestFolder()
        #expect(b.worker.perform(.copy([b.p("in/a.txt")], to: other.path)).problems.first?.trouble == .forbidden)
        let home = NSHomeDirectory()
        for no in ["/", "/System", "/System/Library/x", "/Volumes/Disk", "/Users/someone", "/usr/bin/x", home, home + "/Library", "/Applications"] { #expect(!Worker.belongsToUser(no), "\(no)") }
        for yes in [home + "/x", "/Volumes/Disk/x", "/usr/local/x", "/private/tmp/x", "/Applications/x.app"] { #expect(Worker.belongsToUser(yes), "\(yes)") }
    }

    @Test func lockedAndForbiddenItems() {
        chflags(b.p("in/a.txt"), UInt32(UF_IMMUTABLE)); chflags(b.p("in/dir/b.txt"), UInt32(UF_IMMUTABLE))
        defer { for f in ["in/a.txt", "in/dir/b.txt", "out/dir/b.txt", "trash/dir/b.txt"] { chflags(b.p(f), 0) } }
        for change in [Change.trash([b.p("in/a.txt")]), .rename(b.p("in/a.txt"), to: "x"), .move([b.p("in/a.txt")], to: b.p("out")), .deleteForGood([b.p("in/dir")])] {
            #expect(b.worker.perform(change).problems.first?.trouble == .locked, "\(change)")
        }
        ok(b.worker.perform(.copy([b.p("in/a.txt"), b.p("in/dir")], to: b.p("out"))), 2)
        ok(b.worker.undo(), 2)
        b.folder.mode("out", 0o555)
        #expect(b.worker.perform(.move([b.p("in/dir")], to: b.p("out"))).problems.first?.trouble == .noPermission)
        #expect(b.worker.perform(.copy([b.p("in/dir")], to: b.p("out"))).problems.first?.trouble == .noPermission)
        b.folder.mode("out", 0o755)
        #expect(b.folder.text("in/dir/deep/c.txt") == "c" && b.leftovers.isEmpty)
    }

    @Test func deletingForGoodCanNotBeUndone() {
        ok(b.worker.perform(.rename(b.p("in/a.txt"), to: "z")))
        b.folder.mode("in/dir/deep", 0o500)
        ok(b.worker.perform(.deleteForGood([b.p("in/dir")])))
        #expect(b.tree("in")["/dir"] == nil && b.tree("trash") == ["": "folder"])
        #expect(b.worker.undo()?.problems == [.init(name: "dir", trouble: .gone)])
        ok(b.worker.undo())
        #expect(b.folder.text("in/a.txt") == "a", "the one before can still be undone")
    }

    /// Between looking and opening, something may have put a link where a folder was. It isn't followed.
    @Test func aLinkIsNoFolderToWorkIn() throws {
        b.folder.link("in/way", to: b.p("in/dir"))
        let folder = try Folder(b.p("in"))
        _ = try Folder("dir", in: folder)
        #expect(throws: Trouble.self) { try Folder("way", in: folder) }
    }
    /// The comparison before an original goes looks at tags and other marks as well.
    @Test func aCopyWithoutItsMarksIsNotTheSame() throws {
        b.folder.file("in/one", "same"); b.folder.file("in/two", "same")
        let folder = try Folder(b.p("in"))
        try b.worker.hand.compare(folder, "one", folder, "two", Course())
        #expect(setxattr(b.p("in/one"), "test.tag", "red", 3, 0, 0) == 0)
        #expect(throws: Trouble.losesMarks) { try b.worker.hand.compare(folder, "one", folder, "two", Course()) }
    }
    /// Undo is under way when the second half of an item fails: the first half is turned back too.
    @Test func undoThatFailsHalfway() {
        b.folder.file("in/x", "new"); b.folder.file("out/x", "old")
        ok(b.worker.perform(.move([b.p("in/x")], to: b.p("out")), ask: { _ in (.replace, false) }), 1)
        let before = b.tree("out")
        nonisolated(unsafe) var isFirst = true
        b.worker.hand.beforeChange = { [b] _ in
            // After everything was looked at, something else takes the old item out of the Trash.
            if isFirst { isFirst = false; b.folder.remove("trash/x") }
        }
        #expect(b.worker.undo()?.problems.count == 1)
        b.worker.hand.beforeChange = nil
        #expect(b.tree("out") == before && b.folder.text("in/x") == nil && b.leftovers.isEmpty)
    }
    /// As with the real Trash when the program has no Full Disk Access.
    @Test func aTrashThatCannotBeLookedInto() {
        ok(b.worker.perform(.trash([b.p("in/a.txt")])), 1)
        b.folder.mode("trash", 0o300)
        #expect(b.worker.undo()?.problems == [.init(name: "a.txt", trouble: .trashClosed)])
        b.folder.mode("trash", 0o700)
        #expect(b.worker.undo()?.problems == [] && b.folder.text("in/a.txt") != nil)
    }
    @Test func undoRefusesWhenAnythingHasChanged() {
        ok(b.worker.perform(.copy([b.p("in/a.txt"), b.p("in/dir")], to: b.p("out"))), 2)
        b.folder.file("out/dir/deep/c.txt", "edited")
        let before = b.tree("out")
        #expect(b.worker.undo()?.problems == [.init(name: "dir", trouble: .changedSince)])
        #expect(b.tree("out") == before && b.worker.canUndo, "nothing at all was undone")
        b.folder.remove("out/dir")
        #expect(b.worker.undo()?.problems == [.init(name: "dir", trouble: .notThere)])

        let c = Bench()
        c.folder.file("in/x", "x"); c.folder.folder("out")
        _ = c.worker.perform(.move([c.p("in/x")], to: c.p("out")))
        c.folder.file("in/x", "another")
        #expect(c.worker.undo()?.problems == [.init(name: "x", trouble: .taken)])
        c.folder.remove("in/x"); c.folder.remove("out/x"); c.folder.file("out/x", "x")
        #expect(c.worker.undo()?.problems == [.init(name: "x", trouble: .changedSince)], "another file with the same name")
    }

    @Test func anEditedFileComesBackEdited() {
        ok(b.worker.perform(.move([b.p("in/a.txt")], to: b.p("out"))))
        let file = open(b.p("out/a.txt"), O_WRONLY | O_APPEND); write(file, "!", 1); close(file)
        ok(b.worker.undo())
        #expect(b.folder.text("in/a.txt") == "a!")
    }

    @Test func aNewChangeEndsRedoAndNotesOutliveTheProgram() {
        ok(b.worker.perform(.rename(b.p("in/a.txt"), to: "b")))
        ok(b.worker.perform(.rename(b.p("in/b"), to: "c")))
        let again = Bench.worker(b.p("notes"), b.trash, b.path)
        ok(again.undo())
        #expect(again.canRedo && b.folder.text("in/b") == "a")
        ok(again.perform(.newFolder(in: b.p("in"), name: "n")))
        #expect(!again.canRedo)
        ok(again.undo()); ok(again.undo())
        #expect(b.folder.text("in/a.txt") == "a")
    }

    @Test func stoppingLeavesWholeItems() {
        for n in 1...20 { b.folder.file("in/n\(n)", "x") }
        var left = 45
        let o = b.worker.perform(.copy((1...20).map { b.p("in/n\($0)") }, to: b.p("out")), goOn: { left -= 1; return left > 0 })
        #expect(o.isStopped && o.count > 0 && o.count < 20 && b.tree("out").count == o.count + 1 && b.leftovers.isEmpty, "\(o)")
        #expect(b.worker.undo()?.problems == [] && b.tree("out").count == 1)
    }

    @Test func withoutATrashNothingIsLost() {
        b.folder.file("out/a.txt", "mine")
        b.trash.trouble = .noTrash
        for change in [Change.copy([b.p("in/a.txt")], to: b.p("out")), .move([b.p("in/a.txt")], to: b.p("out"))] {
            #expect(b.worker.perform(change, ask: { _ in (.replace, false) }).problems.first?.trouble == .noTrash)
            #expect(b.folder.text("out/a.txt") == "mine" && b.folder.text("in/a.txt") == "a" && b.leftovers.isEmpty)
        }
        #expect(b.worker.perform(.trash([b.p("in/a.txt")])).problems.first?.trouble == .noTrash)
        ok(b.worker.perform(.copy([b.p("in/dir")], to: b.p("out"))))
        ok(b.worker.undo())
        #expect(b.tree("out")["/dir"] == nil, "the original is there, so the copy could go")
        ok(b.worker.perform(.copy([b.p("in/dir")], to: b.p("out"))))
        b.folder.remove("in/dir")
        #expect(b.worker.undo()?.problems.isEmpty == false && b.folder.text("out/dir/b.txt") == "b", "the last one stays")
    }

    @Test func onlyOneProgramChangesFiles() throws {
        let other = Bench.worker(b.p("notes"), b.trash, b.path), dir = b.p("in/dir")
        nonisolated(unsafe) var trouble: Trouble?
        b.worker.hand.beforeChange = { _ in trouble = other.perform(.trash([dir])).problems.first?.trouble }
        ok(b.worker.perform(.rename(b.p("in/a.txt"), to: "b")))
        #expect(trouble == .busy)
    }

    @Test func aFolderExchangedForALinkIsNotFollowed() throws {
        b.folder.file("secret/s.txt", "s")
        let deep = b.p("in/dir/deep"), aside = b.p("deep"), secret = b.p("secret")
        b.worker.hand.beforeChange = { what in
            guard what == "folder", access(deep + "/c.txt", F_OK) == 0 else { return }
            rename(deep, aside); symlink(secret, deep)
        }
        _ = b.worker.perform(.copy([b.p("in/dir")], to: b.p("out")))
        #expect(!b.tree("out").values.contains { $0.hasPrefix("file s ") })
        #expect(access(aside, F_OK) == 0, "the exchange took place")
    }
}
