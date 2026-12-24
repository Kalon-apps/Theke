import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// A small made-up disk in the test's folder. It is not shown anywhere and is taken away at the end.
final class SmallDisk: @unchecked Sendable {
    let path: String
    private var device = ""
    static let areWanted = ProcessInfo.processInfo.environment["BROWSER_TEST_DISKS"] != nil

    convenience init(_ b: Bench, _ system: String, megabytes: Int = 40) {
        let image = b.p("disk.dmg")
        _ = SmallDisk.hdiutil(["create", "-size", "\(megabytes)m", "-fs", system, "-volname", "test", "-quiet", image])
        self.init(image: image, at: b.folder.folder("disk"))
        mkdir(path + "/trash", 0o755)
    }
    init(image: String, at path: String) {
        self.path = path
        let said = SmallDisk.hdiutil(["attach", "-nobrowse", "-noverify", "-noautoopen", "-noautofsck", "-mountpoint", path, image])
        device = said.split(separator: "\n").first?.split(separator: " ").first.map(String.init) ?? ""
        precondition(device.hasPrefix("/dev/disk"), "no disk: \(said)")
    }
    func takeAway(force: Bool = false) {
        guard !device.isEmpty else { return }
        for _ in 0..<5 { if SmallDisk.hdiutil(["detach", device] + (force ? ["-force"] : [])).contains("ejected") { break }; usleep(200_000) }
        device = ""
    }
    deinit { takeAway(force: true) }

    @discardableResult private static func hdiutil(_ arguments: [String]) -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        p.arguments = arguments
        p.standardOutput = pipe
        p.standardError = pipe
        try! p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}

@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct DiskTests {
    static let systems = ["APFS", "Case-sensitive APFS", "ExFAT", "HFS+", "MS-DOS FAT32"]

    private func tree(_ path: String) -> [String: String] {
        // Other systems keep neither the mode nor every link.
        Bench.tree(path).filter { !$0.key.contains("/._") && !$0.key.hasPrefix("/.") }.mapValues { $0.hasPrefix("file") ? $0.split(separator: " ", omittingEmptySubsequences: false).prefix(2).joined(separator: " ") : $0 }
    }

    @Test(arguments: systems) func thereAndBack(system: String) throws {
        let b = Bench(), disk = SmallDisk(b, system, megabytes: 60)
        defer { disk.takeAway() }
        let marked = b.folder.file("in/a.txt", "a", changed: 1_600_000_000)
        setxattr(marked, "org.test.mark", "hello", 5, 0, 0)
        b.folder.file("in/dir/ä ö.txt", String(repeating: "b", count: 3_000_000)); b.folder.file("in/dir/deep/empty"); b.folder.file("in/dir/deep/x", "x")
        mkdir(disk.path + "/out", 0o755)
        let start = tree(b.p("in")), nothing = ["": "folder"], out = disk.path + "/out", all = [b.p("in/a.txt"), b.p("in/dir")]
        func ok(_ o: Outcome?, _ what: Comment, _ place: SourceLocation = #_sourceLocation) {
            #expect(o?.problems == [], what, sourceLocation: place)
            #expect(b.leftovers.isEmpty, what, sourceLocation: place)
        }
        ok(b.worker.perform(.copy(all, to: out)), "copy")
        #expect(tree(out) == start && tree(b.p("in")) == start)
        ok(b.worker.undo(), "undo copy")
        #expect(tree(out) == nothing)
        ok(b.worker.redo(), "redo copy")
        #expect(tree(out) == start)
        ok(b.worker.undo(), "undo copy")

        ok(b.worker.perform(.move(all, to: out)), "move")
        #expect(tree(out) == start && tree(b.p("in")) == nothing)
        ok(b.worker.undo(), "undo move")
        #expect(tree(out) == nothing && tree(b.p("in")) == start)
        #expect(getxattr(marked, "org.test.mark", nil, 0, 0, 0) == 5)
        var s = stat()
        #expect(stat(marked, &s) == 0 && s.st_mtimespec.tv_sec == 1_600_000_000)
        ok(b.worker.redo(), "redo move")
        #expect(tree(out) == start && tree(b.p("in")) == nothing)

        // On the disk itself.
        ok(b.worker.perform(.rename(out + "/a.txt", to: "z.txt")), "rename")
        ok(b.worker.perform(.rename(out + "/z.txt", to: "Z.txt")), "case")
        #expect(try FileManager.default.contentsOfDirectory(atPath: out).contains("Z.txt"))
        ok(b.worker.undo(), "undo case"); ok(b.worker.undo(), "undo rename")
        ok(b.worker.perform(.newFolder(in: out, name: "new")), "new")
        ok(b.worker.perform(.move([out + "/dir"], to: out + "/new")), "move inside")
        ok(b.worker.undo(), "undo move inside"); ok(b.worker.undo(), "undo new")
        #expect(tree(out) == start)

        // The name is taken.
        b.folder.file("in/a.txt", "other")
        let canReplace = Worker.canSwap(try Folder(out))
        #expect(canReplace == system.contains("APFS") || system == "HFS+")
        for change in [Change.copy([b.p("in/a.txt")], to: out), .move([b.p("in/a.txt")], to: out)] {
            var offered: Bool?
            let o = b.worker.perform(change, ask: { offered = $0.canReplace; return (.replace, false) })
            #expect(offered == canReplace)
            if canReplace {
                ok(o, "replace")
                #expect(tree(out)["/a.txt"] == "file other")
                ok(b.worker.undo(), "undo replace")
            } else { #expect(o.problems == [.init(name: "a.txt", trouble: .cannotReplace)]) }
            #expect(tree(out) == start && tree(b.p("in"))["/a.txt"] == "file other")
        }
        ok(b.worker.perform(.trash([out + "/dir"])), "trash"); ok(b.worker.undo(), "undo trash")
        ok(b.worker.perform(.deleteForGood([out + "/dir"])), "delete")
        #expect(tree(out).count == 2)
    }

    @Test func upperAndLowerCaseToldApart() {
        let b = Bench(), disk = SmallDisk(b, "Case-sensitive APFS")
        defer { disk.takeAway() }
        let from = disk.path + "/both"
        mkdir(from, 0o755)
        for name in ["a", "A"] { try! Data(name.utf8).write(to: URL(fileURLWithPath: from + "/" + name)) }
        b.folder.folder("out")
        let o = b.worker.perform(.move([from], to: b.p("out")))
        #expect(o.problems == [.init(name: "both/A", trouble: .taken)], "the other disk can't hold both names, so nothing is moved")
        #expect(tree(from) == ["": "folder", "/a": "file a", "/A": "file A"] && tree(b.p("out")) == ["": "folder"] && b.leftovers.isEmpty)
    }

    @Test(arguments: ["APFS", "ExFAT"]) func aFullDisk(system: String) {
        let b = Bench(), disk = SmallDisk(b, system, megabytes: 30)
        defer { disk.takeAway() }
        for n in 1...3 { b.folder.file("in/big\(n)", String(repeating: "\(n)", count: 9_000_000)) }
        b.folder.file("in/huge", String(repeating: "h", count: 40_000_000))
        #expect(b.worker.perform(.copy([b.p("in/huge")], to: disk.path)).problems.first?.trouble == .full, "seen before anything is written")
        // The room goes while it is being copied.
        nonisolated(unsafe) var writes = 0
        let room = disk.path + "/room"
        b.worker.hand.beforeChange = { what in
            guard what == "write" else { return }
            writes += 1
            if writes == 12 { let f = open(room, O_CREAT | O_WRONLY, 0o644), block = [UInt8](repeating: 1, count: 1 << 16); while write(f, block, block.count) > 0 {}; close(f) }
        }
        let o = b.worker.perform(.move((1...2).map { b.p("in/big\($0)") }, to: disk.path))
        #expect(o.problems.map(\.trouble) == [.full] && o.isStopped && o.count == 1, "\(o)")
        #expect(b.leftovers.isEmpty && tree(b.p("in"))["/big2"]?.count == 9_000_005 && tree(disk.path)["/big1"]?.count == 9_000_005 && tree(disk.path)["/big2"] == nil)
        unlink(room)
        #expect(b.worker.undo()?.problems == [] && tree(b.p("in"))["/big1"]?.count == 9_000_005)
    }

    @Test(arguments: ["copy to", "move to", "move from"]) func aDiskTakenAwayInTheMiddle(what: String) {
        let b = Bench(), disk = SmallDisk(b, "APFS"), text = String(repeating: "x", count: 9_000_000)
        b.folder.file("in/big", text); b.folder.file("in/small", "s"); b.folder.folder("out")
        if what == "move from" { try! Data(text.utf8).write(to: URL(fileURLWithPath: disk.path + "/big")) }
        nonisolated(unsafe) var writes = 0
        b.worker.hand.beforeChange = { if $0 == "write" { writes += 1; if writes == 4 { disk.takeAway(force: true) } } }
        let o: Outcome
        switch what {
        case "copy to": o = b.worker.perform(.copy([b.p("in/big"), b.p("in/small")], to: disk.path))
        case "move to": o = b.worker.perform(.move([b.p("in/big"), b.p("in/small")], to: disk.path))
        default: o = b.worker.perform(.move([disk.path + "/big"], to: b.p("out")))
        }
        #expect(!o.problems.isEmpty && o.count == 0, "\(o)")
        #expect(tree(b.p("in"))["/big"] == "file " + text && tree(b.p("in"))["/small"] == "file s")
        #expect(tree(b.p("out")) == ["": "folder"] && Bench.tree(b.p("out")).count == 1)
        #expect(Bench.tree(b.p("in")).keys.allSatisfy { !$0.contains(".test-") }, "no hidden folder stays on the disk that is there")
        // The disk comes back with the hidden half; the next start takes it away.
        let back = SmallDisk.again(b)
        defer { back.takeAway() }
        _ = Bench.worker(b.p("notes"), b.trash, b.path).recover()
        #expect(b.leftovers.isEmpty, "\(b.leftovers)")
        if what == "move from" { #expect(tree(disk.path)["/big"] == "file " + text) }
    }

    private func denyRemoving(_ path: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/chmod"); p.arguments = ["+a", "everyone deny delete", path]
        try! p.run(); p.waitUntilExit()
    }
    @Test func anOriginalThatCanNotBeRemovedWholly() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway() }
        b.folder.file("in/dir/keep", "k"); b.folder.file("in/dir/x", "x")
        denyRemoving(b.p("in/dir/keep"))
        let o = b.worker.perform(.move([b.p("in/dir")], to: disk.path))
        #expect(o.problems == [.init(name: "dir", trouble: .restStays)] && b.leftovers.isEmpty)
        #expect(tree(disk.path)["/dir/keep"] == "file k" && tree(disk.path)["/dir/x"] == "file x" && b.folder.text("in/dir/keep") == "k")
        #expect(b.worker.perform(.deleteForGood([b.p("in/dir")])).problems == [.init(name: "dir/keep", trouble: .noPermission)])
        #expect(b.leftovers.isEmpty && b.folder.text("in/dir/keep") == "k")
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/chmod"); p.arguments = ["-N", b.p("in/dir/keep")]; try! p.run(); p.waitUntilExit()
    }

    /// The copy is thrown away between a crash and the next start: then the original must not go.
    @Test func theOriginalStaysWhenTheCopyIsGone() {
        let keeper = Bench(), disk = SmallDisk(keeper, "APFS")
        defer { disk.takeAway() }
        var wasLeaving = false
        for step in 1...60 {
            for old in ["in", "disk/dir", "notes"] where access(keeper.p(old), F_OK) == 0 { keeper.folder.remove(old) }
            keeper.folder.file("in/dir/x", "x")
            let ended = CrashTests.run([keeper.path, keeper.p("notes"), keeper.p("trash"), "\(step)", "move", "replace", disk.path, keeper.p("in/dir")])
            if ended != nil { break }
            wasLeaving = wasLeaving || keeper.folder.text("in/dir/x") == nil
            if access(disk.path + "/dir", F_OK) == 0, keeper.tree("in").values.contains(where: { $0.hasPrefix("file x") }) {
                keeper.folder.remove("disk/dir")
                _ = Bench.worker(keeper.p("notes"), keeper.trash, keeper.path).recover()
                #expect(keeper.folder.text("in/dir/x") == "x", "step \(step)")
            } else { _ = Bench.worker(keeper.p("notes"), keeper.trash, keeper.path).recover() }
            #expect(keeper.leftovers.isEmpty, "step \(step)")
        }
        #expect(wasLeaving)
    }

    /// What arrives on the other disk is not what was sent: the original stays.
    @Test func aCopyThatIsNotTheSame() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway() }
        let big = b.folder.file("in/big", String(repeating: "x", count: 5_000_000)), root = disk.path
        nonisolated(unsafe) var writes = 0
        b.worker.hand.beforeChange = { what in
            guard what == "write" else { return }
            writes += 1
            guard writes == 4, let hidden = try? FileManager.default.contentsOfDirectory(atPath: root).first(where: { $0.hasPrefix(".test-") }) else { return }
            let f = open(root + "/" + hidden + "/big", O_WRONLY); pwrite(f, "?", 1, 100); close(f)
        }
        let o = b.worker.perform(.move([big], to: disk.path))
        #expect(o.problems == [.init(name: "big", trouble: .differs)] && tree(disk.path)["/big"] == nil && b.leftovers.isEmpty && b.folder.text("in/big")?.count == 5_000_000)
    }
    @Test func aFileChangedWhileItIsBeingCopied() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway() }
        let big = b.folder.file("in/big", String(repeating: "x", count: 5_000_000))
        nonisolated(unsafe) var writes = 0
        b.worker.hand.beforeChange = { if $0 == "write" { writes += 1; if writes == 3 { let f = open(big, O_WRONLY); pwrite(f, "new", 3, 0); close(f) } } }
        let o = b.worker.perform(.copy([big], to: disk.path))
        #expect(o.problems == [.init(name: "big", trouble: .changedMeanwhile)] && tree(disk.path)["/big"] == nil && b.leftovers.isEmpty)
    }

    @Test func aFileChangedWhileItIsBeingMoved() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway() }
        let big = b.folder.file("in/big", String(repeating: "x", count: 5_000_000))
        nonisolated(unsafe) var writes = 0
        b.worker.hand.beforeChange = { if $0 == "write" { writes += 1; if writes == 3 { let f = open(big, O_WRONLY); pwrite(f, "new", 3, 4_999_000); close(f) } } }
        let o = b.worker.perform(.move([big], to: disk.path))
        #expect(o.problems == [.init(name: "big", trouble: .changedMeanwhile)] && tree(disk.path)["/big"] == nil && b.leftovers.isEmpty)
        #expect(b.folder.text("in/big")?.contains("new") == true)
    }

    @Test(arguments: ["copy merge", "move replace", "move merge", "move keepBoth", "undo -", "redo -"])
    func endedBeforeEveryStepToAnotherDisk(what: String) {
        // One disk for all steps, emptied in between.
        let keeper = Bench(), disk = SmallDisk(keeper, "APFS")
        defer { disk.takeAway() }
        CrashTests.tryAll(what, on: (keeper, disk.path))
    }

    @Test(arguments: 101...103) func anyChangesOnADisk(round: Int) {
        let system = DiskTests.systems[round - 101 == 1 ? 1 : 0]
        nonisolated(unsafe) var disk: SmallDisk?
        RandomTests.go(UInt64(round), 60) { b in disk = SmallDisk(b, system); return disk!.path + "/root" }
        disk?.takeAway()
    }
}
extension SmallDisk {
    /// The same disk once more.
    static func again(_ b: Bench) -> SmallDisk { SmallDisk(image: b.p("disk.dmg"), at: b.p("disk")) }
}
