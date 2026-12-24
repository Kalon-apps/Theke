import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// Tags, permissions and the lock: whole or not at all, never the rest of a file, and undone exactly.
@Suite struct AttributeTests {
    private static let tagMark = "com.apple.metadata:_kMDItemUserTags", colorMark = "com.apple.FinderInfo"
    static func mark(_ path: String, _ name: String) -> Data? {
        let size = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard size >= 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        return getxattr(path, name, &bytes, size, 0, XATTR_NOFOLLOW) == size ? Data(bytes) : nil
    }
    static func tags(_ path: String) -> [String] { mark(path, tagMark).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String] } ?? [] }
    /// All that a change may touch, and what it must not.
    static func state(_ path: String) -> [String] {
        var s = stat()
        lstat(path, &s)
        let text = s.st_mode & S_IFMT == S_IFREG ? FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) } ?? "-" : ""
        return [String(s.st_mode, radix: 8), "\(s.st_flags)", "\(s.st_mtimespec.tv_sec) \(s.st_mtimespec.tv_nsec)", "\(s.st_ino)", text, mark(path, tagMark)?.base64EncodedString() ?? "none", mark(path, colorMark)?.base64EncodedString() ?? "none"]
    }
    private func set(_ b: Bench, _ names: [String], _ a: Attributes) -> Outcome { b.worker.perform(.attributes(names.map(b.p), a)) }
    private func write(_ path: String, _ name: String, _ data: Data) { _ = data.withUnsafeBytes { setxattr(path, name, $0.baseAddress, data.count, 0, XATTR_NOFOLLOW) } }

    @Test func tagsAreWrittenAsTheFinderWritesThem() throws {
        let b = Bench(), file = b.folder.file("in/a.txt", "a"), before = Self.state(file)
        #expect(set(b, ["in/a.txt"], .tags(add: ["Red\n6", "Work\n0"])).problems.isEmpty)
        #expect(Self.tags(file) == ["Red\n6", "Work\n0"])
        let seen = try URL(fileURLWithPath: file).resourceValues(forKeys: [.tagNamesKey, .labelNumberKey])
        #expect(seen.tagNames == ["Red", "Work"] && seen.labelNumber == 6)
        // The last one that has a colour gives the file its colour.
        _ = set(b, ["in/a.txt"], .tags(add: ["Blue\n4"]))
        #expect(Self.mark(file, Self.colorMark)?[9] == 4 << 1)
        _ = set(b, ["in/a.txt"], .tags(remove: ["Red", "Blue", "Work"]))
        #expect(Self.state(file) == before, "nothing is left of them")
        for _ in 0..<3 { #expect(b.worker.undo()?.problems == []) }
        #expect(Self.state(file) == before)
        for _ in 0..<2 { #expect(b.worker.redo()?.problems == []) }
        #expect(Self.tags(file) == ["Red\n6", "Work\n0", "Blue\n4"])
    }
    @Test func eachOfSeveralKeepsItsOwnTags() {
        let b = Bench()
        for name in ["one", "two"] { b.folder.file("in/" + name, name) }
        _ = set(b, ["in/one"], .tags(add: ["Work\n0"]))
        _ = set(b, ["in/one", "in/two"], .tags(add: ["Red\n6"]))
        #expect(Self.tags(b.p("in/one")) == ["Work\n0", "Red\n6"] && Self.tags(b.p("in/two")) == ["Red\n6"])
        _ = b.worker.undo()
        #expect(Self.tags(b.p("in/one")) == ["Work\n0"] && Self.tags(b.p("in/two")).isEmpty)
    }
    /// The same place holds other things of the Finder, such as an icon of its own.
    @Test func whatElseTheFinderKeepsStays() {
        let b = Bench(), file = b.folder.file("in/a", "a")
        var info = Data(count: 32); info[0] = 0x54; info[8] = 0x04; info[9] = 0x01 | 3 << 1; info[20] = 9
        write(file, Self.colorMark, info)
        write(file, "org.test.mark", Data("hello".utf8))
        _ = set(b, ["in/a"], .tags(add: ["Red\n6"]))
        var wanted = info; wanted[9] = 0x01 | 6 << 1
        #expect(Self.mark(file, Self.colorMark) == wanted && Self.mark(file, "org.test.mark") == Data("hello".utf8))
        _ = b.worker.undo()
        #expect(Self.mark(file, Self.colorMark) == info)
    }
    /// Such a mark needs the right to write, which the owner can give for a moment.
    @Test func aFileThatCanOnlyBeReadGetsTags() {
        let b = Bench(), file = b.folder.file("in/a", "a")
        chmod(file, 0o444)
        #expect(set(b, ["in/a"], .tags(add: ["Red\n6"])).problems.isEmpty)
        #expect(Self.tags(file) == ["Red\n6"] && Self.state(file)[0] == "100444")
        _ = b.worker.undo()
        #expect(Self.tags(file).isEmpty && Self.state(file)[0] == "100444")
    }
    @Test func permissionsOfSeveralAreChangedByWhatWasAsked() {
        let b = Bench()
        for (name, mode) in [("a", 0o644), ("b", 0o4755), ("c", 0o600)] as [(String, mode_t)] { b.folder.file("in/" + name, name); chmod(b.p("in/" + name), mode) }
        b.folder.folder("in/dir"); chmod(b.p("in/dir"), 0o1777)
        let names = ["in/a", "in/b", "in/c", "in/dir"], before = names.map { Self.state(b.p($0)) }
        #expect(set(b, names, .permissions(allow: 0o020, deny: 0o004)).problems.isEmpty)
        #expect(names.map { Self.state(b.p($0))[0] } == ["100660", "104771", "100620", "41773"], "the bits nobody asked about stay")
        _ = b.worker.undo()
        #expect(names.map { Self.state(b.p($0)) } == before)
    }
    @Test func lockingAndUnlocking() {
        let b = Bench(), file = b.folder.file("in/a", "a"), before = Self.state(file)
        defer { lchflags(file, 0) }
        #expect(set(b, ["in/a"], .lock(true)).problems.isEmpty)
        #expect(Self.state(file)[1] == "\(UF_IMMUTABLE)")
        #expect(set(b, ["in/a"], .tags(add: ["Red\n6"])).problems.first?.trouble == .locked)
        #expect(set(b, ["in/a"], .permissions(deny: 0o200)).problems.first?.trouble == .locked)
        #expect(set(b, ["in/a"], .lock(false)).problems.isEmpty && Self.state(file) == before)
        #expect(b.worker.undo()?.problems == [] && Self.state(file)[1] == "\(UF_IMMUTABLE)")
        #expect(b.worker.undo()?.problems == [] && Self.state(file) == before)
        #expect(b.worker.redo()?.problems == [] && Self.state(file)[1] == "\(UF_IMMUTABLE)")
    }
    /// Never what it leads to.
    @Test func aLinkItselfIsChanged() {
        let b = Bench(), goal = b.folder.file("in/goal", "g"), before = Self.state(goal)
        b.folder.link("in/link", to: "goal")
        let link = Self.state(b.p("in/link"))
        #expect(set(b, ["in/link"], .tags(add: ["Red\n6"])).problems.isEmpty)
        #expect(set(b, ["in/link"], .permissions(deny: 0o777)).problems.isEmpty)
        #expect(Self.state(goal) == before && Self.tags(b.p("in/link")) == ["Red\n6"] && Self.state(b.p("in/link"))[0] == link[0])
        _ = b.worker.undo()
        #expect(Self.state(b.p("in/link")) == link && Self.state(goal) == before)
    }
    @Test func whatIsAsItShallBeIsNoChange() {
        let b = Bench(); b.folder.file("in/a", "a")
        for same in [Attributes.permissions(allow: 0o400), .tags(remove: ["Red"]), .lock(false)] { #expect(set(b, ["in/a"], same).problems.isEmpty && !b.worker.canUndo) }
    }
    /// Somebody else has changed the same thing since: that stays, and it is said.
    @Test func undoLeavesWhatOthersHaveChanged() {
        let b = Bench(), file = b.folder.file("in/a", "a")
        _ = set(b, ["in/a"], .permissions(deny: 0o044))
        chmod(file, 0o640)
        #expect(b.worker.undo()?.problems.first?.trouble == .changedSince && Self.state(file)[0] == "100640")
        // Something else about it doesn't matter.
        _ = set(b, ["in/a"], .tags(add: ["Red\n6"]))
        chmod(file, 0o600)
        #expect(b.worker.undo()?.problems == [] && Self.state(file)[0] == "100600" && Self.tags(file).isEmpty)
    }
    @Test func undoOfSeveralLooksAtAllBeforeTheFirst() {
        let b = Bench()
        for name in ["a", "b"] { b.folder.file("in/" + name, name) }
        _ = set(b, ["in/a", "in/b"], .tags(add: ["Red\n6"]))
        b.folder.remove("in/a")
        #expect(b.worker.undo()?.problems.first?.trouble == .notThere && Self.tags(b.p("in/b")) == ["Red\n6"])
    }
    @Test func oneThatFailsDoesNotStopTheOthers() {
        let b = Bench(); b.folder.file("in/b", "b")
        let o = set(b, ["in/gone", "in/b"], .tags(add: ["Red\n6"]))
        #expect(o.count == 1 && o.problems.map(\.trouble) == [.notThere] && Self.tags(b.p("in/b")) == ["Red\n6"])
        let other = Worker(journal: b.p("notes"), trash: b.trash, name: "test") { _ in false }
        #expect(other.perform(.attributes([b.p("in/b")], .permissions(deny: 0o777))).problems.map(\.trouble) == [.forbidden] && Self.state(b.p("in/b"))[0] == "100644")
    }
    @Test func theTitlesSayWhatWasDone() {
        func title(_ a: Attributes) -> String { Worker.doneTitle(Worker.title(.attributes(["/x/a.txt"], a))) }
        #expect(title(.tags(add: ["Red\n6"])) == "Changed the tags of “a.txt”" && title(.permissions(deny: 1)) == "Changed the permissions of “a.txt”")
        #expect(title(.lock(true)) == "Locked “a.txt”" && title(.lock(false)) == "Unlocked “a.txt”")
    }

    /// What a disk can't keep is said, and nothing is left of the try.
    @Test(.enabled(if: SmallDisk.areWanted), arguments: ["ExFAT", "HFS+", "MS-DOS"]) func otherDisks(system: String) {
        let b = Bench(), disk = SmallDisk(b.folder, system)
        defer { disk.takeAway() }
        let file = b.folder.file("disk/a.txt", "a"), before = Self.state(file)
        #expect(set(b, ["disk/a.txt"], .tags(add: ["Red\n6"])).problems.isEmpty && Self.tags(file) == ["Red\n6"])
        #expect(b.worker.undo()?.problems == [] && Self.state(file) == before)
        let o = set(b, ["disk/a.txt"], .permissions(deny: 0o177))
        #expect(system == "HFS+" ? o.problems.isEmpty && Self.state(file)[0] == "100600" : o.problems.map(\.trouble) == [.notKept] && Self.state(file) == before, "\(o.problems) \(Self.state(file))")
        if system == "HFS+" { #expect(b.worker.undo()?.problems == []) }
        let locked = set(b, ["disk/a.txt"], .lock(true))
        #expect(locked.problems.isEmpty && Self.state(file)[1] != before[1], "\(locked.problems)")
        #expect(b.worker.undo()?.problems == [] && Self.state(file) == before)
    }

    /// Ended at any moment, each item is as before or done, and undo leads back.
    @Test(arguments: ["permissions", "tags", "lock"], ["do", "undo", "redo"]) func endedBeforeEveryStep(change: String, turn: String) {
        let names = ["in/a.txt", "in/dir", "in/link"], attributes: Attributes = change == "tags" ? .tags(add: ["Red\n6"]) : change == "lock" ? .lock(true) : .permissions(allow: 0o020, deny: 0o444)
        func fill() -> Bench {
            let b = Bench()
            b.folder.file("in/a.txt", "a"); b.folder.folder("in/dir"); b.folder.link("in/link", to: "a.txt")
            chmod(b.p("in/a.txt"), 0o544)
            for (i, name) in names.enumerated() { var t = [timespec(tv_sec: 1000 + i, tv_nsec: 0), timespec(tv_sec: 1000 + i, tv_nsec: 0)]; utimensat(AT_FDCWD, b.p(name), &t, AT_SYMLINK_NOFOLLOW) }
            return b
        }
        /// Without the number of the file, which is another one in each bench.
        func states(_ b: Bench) -> [[String]] { names.map { name in Self.state(b.p(name)).enumerated().filter { $0.offset != 3 }.map(\.element) } }
        let model = fill(), origin = states(model)
        defer { for name in names { lchflags(model.p(name), 0) } }
        #expect(set(model, names, attributes).problems.isEmpty)
        let done = states(model)
        #expect(done != origin)
        for step in 1...200 {
            let b = fill()
            defer { for name in names { lchflags(b.p(name), 0) } }
            if turn != "do" { #expect(set(b, names, attributes).problems.isEmpty && states(b) == done) }
            if turn == "redo" { #expect(b.worker.undo()?.problems == [] && states(b) == origin) }
            let ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", turn == "do" ? change : turn, "-", "-"] + names.map(b.p))
            let again = Bench.worker(b.p("notes"), b.trash, b.path)
            _ = again.recover()
            #expect(again.recover().isEmpty)
            for (i, now) in states(b).enumerated() { #expect(now == origin[i] || now == done[i], "step \(step): \(names[i]) is in between: \(now)") }
            for _ in 0..<3 { guard let o = again.undo() else { break }; #expect(o.problems == [], "step \(step): \(o)") }
            #expect(states(b) == origin, "step \(step), was killed: \(ended == nil)")
            if let ended { #expect(ended == 0 && step > 8, "\(step) steps"); return }
        }
        Issue.record("it never came to an end")
    }
}
