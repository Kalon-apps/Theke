import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// Copies to another disk are noted in groups before they are made. The program ends before every step of such a change, and the power takes away
/// all notes that were not waited for, one by one, also in the middle of a group.
@Suite(.enabled(if: SmallDisk.areWanted)) struct GroupTests {
    private static let names = ["1.txt", "2.txt", "3.txt", "4", "5", "6.txt", "7.txt", "8.txt", "9.txt"]
    private static func fill(_ b: Bench) {
        for old in ["in", "disk/out", "trash", "disk/trash", "notes"] where access(b.p(old), F_OK) == 0 { b.folder.remove(old) }
        b.folder.folder("trash"); b.folder.folder("disk/trash")
        for n in [1, 2, 3, 6, 8, 9] { b.folder.file("in/\(n).txt", "text \(n)") }
        b.folder.file("in/7.txt", "")
        b.folder.file("in/4/a.txt", "text a"); b.folder.file("in/4/deep/b.txt", "text b"); b.folder.link("in/5", to: "1.txt")
        b.folder.file("disk/out/3.txt", "was here"); b.folder.file("disk/out/other.txt", "was here too")
    }
    private static func notes(_ b: Bench) -> (path: String, lines: [Data]) {
        let last = ((try? FileManager.default.contentsOfDirectory(atPath: b.p("notes"))) ?? []).compactMap { $0.hasSuffix(".jsonl") ? Int($0.dropLast(6)) : nil }.max() ?? 0, path = b.p("notes/\(last).jsonl")
        return (path, (FileManager.default.contents(atPath: path) ?? Data()).split(separator: 10))
    }
    /// How many notes have arrived for sure.
    private static func sure(_ lines: [Data]) -> Int {
        (lines.lastIndex { line in switch try? JSONDecoder().decode(Line.self, from: line) { case .coming, .workFolder: true; default: false } } ?? 0) + 1
    }
    /// The bytes did not get to the disk; size and dates did.
    private static func breakAll(_ folder: String) -> Int {
        var count = 0
        for case let path as String in FileManager.default.enumerator(atPath: folder) ?? .init() {
            var s = stat()
            guard lstat(folder + "/" + path, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_size > 0, !path.contains(".test-"), FileManager.default.contents(atPath: folder + "/" + path)!.starts(with: Data("text".utf8)) else { continue }
            let file = open(folder + "/" + path, O_WRONLY); _ = write(file, [UInt8](repeating: 0, count: Int(s.st_size)), Int(s.st_size))
            futimens(file, [s.st_atimespec, s.st_mtimespec]); close(file)
            count += 1
        }
        return count
    }

    @Test(arguments: [false, true]) func endedAndNotesMissing(isBroken: Bool) {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway() }
        var step = 1, cuts = 0, inTheMiddle = 0, found = 0
        while step < 400 {
            var missing = 0, ended: Int32?
            while true {
                GroupTests.fill(b)
                let start = [b.tree("in"), b.tree("disk/out")]
                ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", "copy", "keepBoth", b.p("disk/out")] + GroupTests.names.map { b.p("in/" + $0) })
                let (path, lines) = GroupTests.notes(b), left = lines.count - missing
                guard left >= GroupTests.sure(lines), left > 0 else { break }
                try! (Data(lines[..<left].joined(separator: [10])) + [10]).write(to: URL(fileURLWithPath: path))
                let when = "step \(step), \(missing) missing, \(left) left"
                cuts += 1
                let copied = b.tree("disk/out").keys.filter { !$0.contains(".test-") }.count - start[1].count
                if missing > 1, copied > 0 { inTheMiddle += 1 }
                let broken = isBroken && ended == nil ? GroupTests.breakAll(b.p("disk/out")) : 0
                let w = Bench.worker(b.p("notes"), b.trash, b.path), told = w.recover()
                #expect(b.leftovers.isEmpty, "\(when): \(b.leftovers)")
                #expect(w.recover().isEmpty, "\(when)")
                let now = b.tree("disk/out")
                for (name, content) in start[1] where !name.isEmpty { #expect(now[name] == content, "\(when): \(name)") }
                #expect(!now.values.contains { $0.contains("\0") }, "\(when): a broken copy stays: \(now)")
                if broken > 0 { found += 1; #expect(told.first?.damaged.isEmpty == false, "\(when): it is told") } else { #expect(told.first?.damaged ?? [] == [], "\(when): \(told)") }
                if broken == 0 { #expect(now.count - start[1].count == copied, "\(when): what was whole stays") }
                if w.canUndo { let o = w.undo(); #expect(o?.problems == [], "\(when): \(String(describing: o))") }
                #expect([b.tree("in"), b.tree("disk/out")] == start, "\(when), after undo")
                #expect(b.leftovers.isEmpty)
                missing += 1
            }
            if ended != nil { break }
            step += 1
        }
        #expect(step > 20 && step < 400 && cuts > step && inTheMiddle > 20 && (!isBroken || found > 20), "\(step) steps, \(cuts) cuts, \(inTheMiddle) in the middle, \(found) with something broken")
    }

    /// One wait for a group, and none of them holds up the first file.
    @Test func fewWaitsForManyFiles() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway() }
        for n in 0..<500 { b.folder.file("in/\(n).txt", "x\(n)") }
        b.folder.folder("disk/out")
        nonisolated(unsafe) var waits = 0, beforeFirst: Int?
        b.worker.journal.onWait = { if $0 { waits += 1 } }
        b.worker.hand.beforeChange = { if beforeFirst == nil, $0 == "copy" { beforeFirst = waits } }
        let o = b.worker.perform(.copy((0..<500).map { b.p("in/\($0).txt") }, to: b.p("disk/out")))
        #expect(o.count == 500 && o.problems == [] && waits > 1 && waits <= 14, "\(waits) waits")
        #expect(beforeFirst.map { $0 <= 2 } == true, "\(String(describing: beforeFirst))")
        // Only the first ones were noted with the first wait.
        if case .coming(let first, _)? = GroupTests.notes(b).lines.lazy.compactMap({ try? JSONDecoder().decode(Line.self, from: $0) }).first(where: { if case .coming = $0 { return true }; return false }) { #expect(first.count == 1) } else { Issue.record("no group") }
        #expect(b.worker.undo()?.problems == [] && b.tree("disk/out").count == 1)
    }
    /// Stopped in the middle of a group: what is copied is whole, the rest was never there.
    @Test func stoppedInTheMiddle() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway() }
        for n in 0..<40 { b.folder.file("in/\(n).txt", "x\(n)") }
        b.folder.folder("disk/out")
        let o = b.worker.perform(.copy((0..<40).map { b.p("in/\($0).txt") }, to: b.p("disk/out")), goOn: { !FileManager.default.fileExists(atPath: b.p("disk/out/9.txt")) })
        #expect(o.isStopped && o.count == 10 && b.tree("disk/out").count == 11 && b.leftovers.isEmpty, "\(o.count)")
        #expect(b.worker.recover().isEmpty)
        #expect(b.worker.undo()?.count == 10 && b.tree("disk/out").count == 1)
    }
    /// Somebody else has put a file of that name there after the crash. It is not taken for a copy.
    @Test func whatIsNotOursStays() throws {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        defer { disk.takeAway() }
        for n in 0..<3 { b.folder.file("in/\(n).txt", "text \(n)") }
        b.folder.folder("disk/out")
        #expect(b.worker.perform(.copy((0..<3).map { b.p("in/\($0).txt") }, to: b.p("disk/out"))).count == 3)
        let (path, lines) = GroupTests.notes(b)
        try (Data(lines.prefix(GroupTests.sure(lines)).joined(separator: [10])) + [10]).write(to: URL(fileURLWithPath: path))
        b.folder.remove("disk/out/2.txt"); usleep(20_000); b.folder.file("disk/out/2.txt", "of somebody")
        // In the time of a test folder every file has the same date; this one is made later.
        var later = attrlist(), made = timespec(tv_sec: 1_800_000_000, tv_nsec: 5)
        later.bitmapcount = u_short(ATTR_BIT_MAP_COUNT); later.commonattr = attrgroup_t(ATTR_CMN_CRTIME)
        setattrlist(b.p("disk/out/2.txt"), &later, &made, MemoryLayout<timespec>.size, 0)
        let w = Bench.worker(b.p("notes"), b.trash, b.path)
        #expect(w.recover().first?.damaged == [])
        #expect(w.undo()?.problems == [] && b.tree("disk/out").keys.sorted() == ["", "/2.txt"] && b.folder.text("disk/out/2.txt") == "of somebody")
    }
    /// Sticks keep dates less exactly.
    @Test func brokenOnesAreFoundOnAStick() throws {
        let b = Bench(), disk = SmallDisk(b, "ExFAT")
        defer { disk.takeAway() }
        for n in 0..<5 { b.folder.file("in/\(n).txt", "text \(n)") }
        b.folder.folder("disk/out")
        #expect(b.worker.perform(.copy((0..<5).map { b.p("in/\($0).txt") }, to: b.p("disk/out"))).count == 5)
        let (path, lines) = GroupTests.notes(b)
        try (Data(lines.prefix(GroupTests.sure(lines)).joined(separator: [10])) + [10]).write(to: URL(fileURLWithPath: path))
        #expect(GroupTests.breakAll(b.p("disk/out")) == 5)
        let told = Bench.worker(b.p("notes"), b.trash, b.path).recover()
        #expect(told.first?.damaged.sorted() == (0..<5).map { "\($0).txt" }, "\(told)")
        #expect(b.tree("disk/out").filter { $0.key.hasSuffix(".txt") && !$0.key.contains("/._") }.isEmpty)
    }
}
