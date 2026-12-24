import Archives
import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// What the eighth reviewer of changing files found.
@Suite(.serialized) struct EighthReviewedTests {
    /// The disk doesn't tell upper from lower case.
    @Test func whatArrivedIsNotReplacedByTheSameNameInOtherLetters() {
        let b = Bench()
        b.folder.file("one/Photo.jpg", "first"); b.folder.file("two/photo.jpg", "second")
        b.folder.file("three/old", "new"); b.folder.file("out/old", "old")
        var asked: [String] = []
        let o = b.worker.perform(.move([b.p("three/old"), b.p("one/Photo.jpg"), b.p("two/photo.jpg")], to: b.p("out"))) { c in
            asked.append(Worker.name(c.target))
            return asked.count == 1 ? (.replace, true) : (.keepBoth, false)
        }
        #expect(o.problems == [] && asked == ["old", "Photo.jpg"], "\(asked) \(o)")
        #expect(b.folder.text("out/Photo.jpg") == "first" && b.folder.text("out/photo 2.jpg") == "second")
    }
    /// macOS notes the hidden folder as the place of what was replaced.
    @Test func whatWasReplacedIsPutBackWhereItStood() throws {
        let b = Bench()
        b.worker.home = b.path
        b.folder.folder("out"); b.folder.file(".Trash/a", "old")
        try FinderStore.putBack([(name: "a", folder: String(b.p("out").dropFirst()) + "/" + b.worker.mark + "1x2y/", old: "a")]).write(to: URL(fileURLWithPath: b.p(".Trash/.DS_Store")))
        #expect(b.worker.origins([b.p(".Trash/a")]) == [b.p(".Trash/a"): b.p("out/a")])
    }
    @Test func aFolderGoesBelowOneThatMayOnlyBeEntered() {
        let b = Bench()
        b.folder.file("in/dir/a", "a"); b.folder.folder("up/out"); b.folder.mode("up", 0o311)
        defer { b.folder.mode("up", 0o755) }
        #expect(b.worker.perform(.copy([b.p("in/dir")], to: b.p("up/out"))).problems == [])
        #expect(b.worker.perform(.move([b.p("up/out/dir")], to: b.p("up/out/dir"))).problems.map(\.trouble) == [.intoItself])
    }
    /// Nothing would fit for the others either, and that is said.
    @Test func aFullDiskStopsAll() {
        let b = Bench()
        for i in 0..<5 { b.folder.file("in/\(i)", "x") }
        final class Full: TrashCan, @unchecked Sendable {
            let can: StandInTrash
            var n = 0
            init(_ can: StandInTrash) { self.can = can }
            func put(_ path: String) throws -> String { n += 1; if n > 2 { throw Trouble.full }; return try can.put(path) }
        }
        let o = Bench.worker(b.p("notes2"), Full(b.trash), b.path).perform(.trash((0..<5).map { b.p("in/\($0)") }))
        #expect(o.count == 2 && o.isStopped && o.problems == [.init(name: "2", trouble: .full)], "\(o)")
    }
    @Test func aNameWithTheSlashOfTheFinderCanBeCompressed() {
        let b = Bench()
        b.folder.file("in/12:2023.pdf", "x")
        #expect(b.worker.perform(.compress([b.p("in/12:2023.pdf")], to: b.p("in/12:2023.pdf.zip"), .zip)).problems == [])
        #expect(b.worker.perform(.compress([b.p("in/12:2023.pdf")], to: b.p("in/3:2.zip"), .zip)).problems == [])
        b.folder.file("in/a", "x")
        #expect(b.worker.perform(.compress([b.p("in/a")], to: b.p("in/3:4.zip"), .zip)).problems.map(\.trouble) == [.colon])
    }
    /// As any new file, also for others in a shared folder.
    @Test func anArchiveMayBeReadByOthers() {
        let b = Bench()
        b.folder.file("in/a", "x")
        _ = b.worker.perform(.compress([b.p("in/a")], to: b.p("in/a.zip"), .zip)); _ = b.worker.perform(.newFile(in: b.p("in"), name: "n"))
        var one = stat(), two = stat()
        stat(b.p("in/a.zip"), &one); stat(b.p("in/n"), &two)
        #expect(one.st_mode == two.st_mode)
    }
    /// A zip has room for dates from 1970 to 2106 only. The nearest is better than one in another century.
    @Test func datesThatAZipCantHoldBecomeTheNearestOne() {
        for (when, then) in [(-300_000_000, 0), (4_500_000_000, 4_294_967_295), (1_600_000_000, 1_600_000_000)] {
            let b = Bench()
            b.folder.file("in/a", "a", changed: when); b.folder.folder("out")
            _ = b.worker.perform(.compress([b.p("in/a")], to: b.p("in/a.zip"), .zip))
            _ = b.worker.perform(.extract([b.p("in/a.zip")], to: b.p("out")))
            var s = stat()
            stat(b.p("out/a"), &s)
            #expect(abs(s.st_mtimespec.tv_sec - then) <= 2, "\(when): \(s.st_mtimespec.tv_sec)")
        }
    }
}

@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct EighthReviewedDiskTests {
    private func write(_ path: String, _ text: String) {
        let f = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        _ = Darwin.write(f, text, text.utf8.count)
        close(f)
    }
    private func text(_ path: String) -> String? { FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) } }

    /// Beside "x" macOS keeps its marks in "._x" on such a disk. But a file of that name can also be somebody's own.
    @Test(arguments: ["ExFAT", "MS-DOS FAT32"]) func aFileThatOnlyLooksLikeTheNotesOfMacOSIsKept(_ system: String) {
        let b = Bench(), disk = SmallDisk(b, system)
        defer { disk.takeAway(force: true) }
        mkdir(disk.path + "/d", 0o755)
        write(disk.path + "/d/x", "content"); write(disk.path + "/d/._x", "somebody's own")
        b.folder.folder("out"); b.folder.folder("moved")
        let copied = b.worker.perform(.copy([disk.path + "/d"], to: b.p("out")))
        #expect(copied.problems == [] && text(b.p("out/d/._x")) == "somebody's own" && text(b.p("out/d/x")) == "content", "\(copied)")
        let moved = b.worker.perform(.move([disk.path + "/d"], to: b.p("moved")))
        #expect(moved.problems == [] && text(b.p("moved/d/._x")) == "somebody's own" && access(disk.path + "/d", F_OK) != 0, "\(moved)")
        #expect(b.leftovers.isEmpty)
    }
    /// The system takes it along with its neighbour, whatever is in it.
    @Test(arguments: ["ExFAT", "MS-DOS FAT32"]) func itIsKeptWhenItsNeighbourGoesAlone(_ system: String) {
        for way in ["move away", "delete", "trash", "rename"] {
            let b = Bench(), disk = SmallDisk(b, system)
            defer { disk.takeAway(force: true) }
            write(disk.path + "/x", "content"); write(disk.path + "/._x", "somebody's own")
            b.folder.folder("out")
            let change: Change = switch way {
            case "move away": .move([disk.path + "/x"], to: b.p("out"))
            case "delete": .deleteForGood([disk.path + "/x"])
            case "trash": .trash([disk.path + "/x"])
            default: .rename(disk.path + "/x", to: "y")
            }
            let o = b.worker.perform(change)
            let all = runTool("/usr/bin/find", [b.path, "-name", "._*"], in: b.path).split(separator: "\n").compactMap { text(String($0)) }
            #expect(all.contains("somebody's own"), "\(system), \(way): \(o)")
        }
    }
    /// The original may be read, but not taken away.
    @Test func whatMayNotBeTakenAwayIsNotCopiedFirst() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway(force: true) }
        b.folder.file("in/a", "a")
        runTool("/bin/chmod", ["+a", "everyone deny delete", b.p("in/a")], in: b.path)
        defer { runTool("/bin/chmod", ["-N", b.p("in/a")], in: b.path) }
        let o = b.worker.perform(.move([b.p("in/a")], to: disk.path))
        #expect(o.problems.map(\.trouble) == [.noPermission] && access(disk.path + "/a", F_OK) != 0 && b.folder.text("in/a") == "a", "\(o)")
        #expect(b.leftovers.isEmpty)
    }
    /// Whatever ends the move after the copy is in its place: both are there, and that is said.
    @Test(arguments: [true, false]) func aCopyThatIsInItsPlaceIsNotCalledUndone(isStopped: Bool) {
        let b = Bench(), disk = SmallDisk(b, "APFS"), original = b.p("in/a"), goal = disk.path + "/a"
        defer { runTool("/bin/chmod", ["-N", original], in: b.path); disk.takeAway(force: true) }
        b.folder.file("in/a", "a")
        nonisolated(unsafe) var isClosed = false
        b.worker.hand.beforeChange = { [folder = b.path] _ in
            guard !isStopped, !isClosed, access(goal, F_OK) == 0 else { return }
            isClosed = true
            runTool("/bin/chmod", ["+a", "everyone deny delete", original], in: folder)
        }
        let o = b.worker.perform(.move([original], to: disk.path), goOn: { !isStopped || access(goal, F_OK) != 0 })
        // Stopped too late, it is simply done.
        let isDone = o.count == 1 && access(original, F_OK) != 0
        #expect(isDone && isStopped || b.folder.text("in/a") == "a" && (access(goal, F_OK) == 0 ? o.problems.map(\.trouble) == [.originalStays] : isStopped && o.isStopped && o.problems == []), "\(o)")
        b.worker.hand.beforeChange = nil
        if access(goal, F_OK) != 0 { return }
        #expect(b.worker.undo()?.problems == [] && access(goal, F_OK) != 0 && b.folder.text("in/a") == "a" && b.leftovers.isEmpty)
    }
}
