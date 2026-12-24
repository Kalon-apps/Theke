import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// What the seventh reviewer of changing files found.
@Suite(.serialized) struct SeventhReviewedTests {
    /// "Replace, for all" is meant for what was there before.
    @Test func whatArrivedInAFolderIsNotReplacedByTheNext() {
        let b = Bench()
        b.folder.file("one/x/a", "first"); b.folder.file("two/x/a", "second")
        b.folder.file("out/old", "old"); b.folder.file("three/old", "new")
        var asked: [String] = []
        let o = b.worker.perform(.copy([b.p("three/old"), b.p("one/x"), b.p("two/x")], to: b.p("out"))) { c in
            asked.append(Worker.name(c.target))
            return asked.count == 1 ? (.replace, true) : c.canMerge ? (.merge, false) : (.keepBoth, false)
        }
        #expect(o.problems == [] && asked == ["old", "x", "a"], "\(asked) \(o)")
        #expect(b.folder.text("out/old") == "new" && b.folder.text("out/x/a") == "first" && b.folder.text("out/x/a 2") == "second")
    }
    @Test func aSlashInANameIsNamed() {
        #expect(Names.check("a/b")?.reason == "a name can't have “/” in it")
    }
    /// Where nothing can go to a Trash.
    @Test func somethingNewAndEmptyCanBeUndoneWithoutATrash() {
        for change in [Change.newFolder(in: "in", name: "n"), .newFile(in: "in", name: "n")] {
            for isTouched in [false, true] {
                let b = Bench()
                b.folder.folder("in"); b.trash.trouble = .noTrash
                let real: Change = if case .newFolder = change { .newFolder(in: b.p("in"), name: "n") } else { .newFile(in: b.p("in"), name: "n") }
                #expect(b.worker.perform(real).problems == [])
                if isTouched { if case .newFolder = change { b.folder.file("in/n/x", "x") } else { b.folder.file("in/n", "x") } }
                let o = b.worker.undo()
                #expect((o?.count == 1) == !isTouched && (access(b.p("in/n"), F_OK) == 0) == isTouched, "\(String(describing: o))")
                #expect(b.leftovers.isEmpty)
            }
        }
    }
    @Test func replacingIsNotOfferedWhereTheOldOneHasNoTrash() {
        let b = Bench()
        b.folder.file("in/a", "new"); b.folder.file("out/a", "old")
        b.trash.isThere = false
        var offered: Bool?
        _ = b.worker.perform(.copy([b.p("in/a")], to: b.p("out"))) { offered = $0.canReplace; return (.skip, false) }
        #expect(offered == false)
    }
}

@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct SeventhReviewedDiskTests {
    @Test func aHiddenFolderThatWasEmptiedEndsNothing() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway(force: true) }
        b.folder.file("in/a", "a")
        b.worker.journal.beforeNote = { [path = disk.path] in
            for name in (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] where name.hasPrefix(".test-") { unlink(path + "/" + name + "/a") }
        }
        let o = b.worker.perform(.copy([b.p("in/a")], to: disk.path))
        #expect(o.count == 0 && o.problems.map(\.trouble) == [.changedMeanwhile] && b.folder.text("in/a") == "a" && !(access(b.p("disk/a"), F_OK) == 0), "\(o)")
    }
    @Test func aFolderWithADiskInsideDoesNotGoToTheTrash() {
        let b = Bench()
        b.folder.file("in/album/a", "a")
        let image = Bench()
        let disk = SmallDisk(image, "APFS"); disk.takeAway()
        let inside = SmallDisk(image: image.p("disk.dmg"), at: b.folder.folder("in/album/stick"))
        defer { inside.takeAway(force: true) }
        b.folder.file("in/album/stick/film", "film")
        #expect(b.worker.perform(.trash([b.p("in/album")])).problems.map(\.trouble) == [.holdsDisk])
        #expect(b.worker.perform(.trash([b.p("in/album/stick")])).problems.map(\.trouble) == [.holdsDisk], "the disk itself")
        b.folder.file("new/album/b", "b")
        for change in [Change.move([b.p("new/album")], to: b.p("in")), .copy([b.p("new/album")], to: b.p("in"))] {
            #expect(b.worker.perform(change) { _ in (.replace, false) }.problems.map(\.trouble) == [.holdsDisk])
        }
        #expect(b.folder.text("in/album/stick/film") == "film" && b.folder.text("new/album/b") == "b" && b.leftovers.isEmpty)
    }
    @Test(arguments: ["tag", "comment", "colour"]) func aCopyThatGotATagIsNotDeletedByUndo(mark: String) {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway(force: true) }
        b.folder.file("in/a", "a")
        #expect(b.worker.perform(.copy([b.p("in/a")], to: disk.path)).problems == [])
        let path = disk.path + "/a"
        switch mark {
        case "tag": #expect(setxattr(path, "com.apple.metadata:_kMDItemUserTags", "red", 3, 0, 0) == 0)
        case "comment": #expect(setxattr(path, "com.apple.metadata:kMDItemFinderComment", "mine", 4, 0, 0) == 0)
        default: #expect(setxattr(path, "com.apple.FinderInfo", [0, 0, 0, 0, 0, 0, 0, 0, 0, 4] + [UInt8](repeating: 0, count: 22), 32, 0, 0) == 0)
        }
        b.trash.trouble = .noTrash
        let o = b.worker.undo()
        #expect(o?.count == 0 && o?.problems.map(\.trouble) == [.changedSince] && b.folder.text("disk/a") == "a", "\(String(describing: o))")
    }
    @Test(arguments: ["APFS", "HFS+", "ExFAT", "MS-DOS FAT32"]) func onlyDisksThatCanExchangeAreSaidTo(system: String) throws {
        let b = Bench(), disk = SmallDisk(b, system, megabytes: 60)
        defer { disk.takeAway(force: true) }
        for n in ["a", "b"] { b.folder.file("disk/" + n, n) }
        let works = renamex_np(disk.path + "/a", disk.path + "/b", UInt32(RENAME_SWAP)) == 0
        // FAT exchanges two files, but doesn't promise it.
        #expect(try Worker.canSwap(Folder(disk.path)) == (system == "APFS") && (works || system != "APFS"), "\(system) \(works)")
    }
}
