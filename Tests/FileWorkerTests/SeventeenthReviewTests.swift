import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// What a fresh reviewer found in the work on held items.
@Suite struct SeventeenthReviewTests {
    let b = Bench()
    func home() { b.folder.remove("trash"); b.trash = StandInTrash(b.p(".Trash")) }
    func back(_ from: String, _ to: String) -> Outcome { b.worker.perform(.putBack([PutBack(b.p(from), to: b.p(to), makesFolder: false)]), loosen: { _ in true }) }

    @Test func aStaleLock() {
        home()
        b.folder.file("in/a.txt", "a"); b.folder.lock("in/a.txt")
        #expect(b.worker.perform(.trash([b.p("in/a.txt")]), loosen: { _ in true }).problems == [])
        #expect(back(".Trash/a.txt", "in/a.txt").problems == [])
        #expect(b.folder.hold("in/a.txt") == "locked 644")
        #expect(b.worker.perform(.attributes([b.p("in/a.txt")], .lock(false))).problems == [])
        #expect(b.worker.perform(.trash([b.p("in/a.txt")]), loosen: { _ in true }).problems == [])
        #expect(back(".Trash/a.txt", "in/a.txt").problems == [])
        #expect(b.folder.hold("in/a.txt") == "644", "the user had unlocked it")
    }
    @Test func undoOfRenamingAReadOnlyFolderAndWhatIsInIt() {
        b.folder.file("in/shut/a.txt", "a"); b.folder.mode("in/shut", 0o555)
        let o = b.worker.perform(.renameMany([Renaming(b.p("in/shut"), to: "open"), Renaming(b.p("in/shut/a.txt"), to: "b.txt")]), loosen: { _ in true })
        #expect(o.problems == [] && b.folder.text("in/open/b.txt") == "a", "\(o)")
        let u = b.worker.undo()
        #expect(u?.problems == [] && b.folder.text("in/shut/a.txt") == "a", "\(String(describing: u)) \(b.tree("in"))")
    }
    @Test func undoOfRenamingALockedOneInARenamedFolder() {
        b.folder.file("in/dir/a.txt", "a"); b.folder.lock("in/dir/a.txt")
        let o = b.worker.perform(.renameMany([Renaming(b.p("in/dir"), to: "two"), Renaming(b.p("in/dir/a.txt"), to: "b.txt")]), loosen: { _ in true })
        #expect(o.problems == [] && b.folder.text("in/two/b.txt") == "a", "\(o)")
        let u = b.worker.undo()
        #expect(u?.problems == [] && b.folder.text("in/dir/a.txt") == "a", "\(String(describing: u)) \(b.tree("in"))")
    }
    @Test func gatherInTheReadOnlyFolderItself() {
        b.folder.file("shut/a.txt", "a"); b.folder.file("shut/b.txt", "b"); b.folder.mode("shut", 0o555)
        var asked: [Held] = []
        let o = b.worker.perform(.gather([b.p("shut/a.txt"), b.p("shut/b.txt")], in: b.p("shut"), name: "new"), loosen: { asked.append($0); return true })
        #expect(o.problems == [] && b.folder.text("shut/new/a.txt") == "a", "asked \(asked): \(o)")
    }
    @Test func unreadableAndLocked() {
        b.folder.file("in/secret", "s"); b.folder.mode("in/secret", 0o000); b.folder.lock("in/secret")
        let o = b.worker.perform(.trash([b.p("in/secret")]), loosen: { _ in true })
        #expect(o.problems == [], "\(o)")
    }
    @Test func unreadableBesideALockedOne() {
        b.folder.file("in/secret", "s"); b.folder.mode("in/secret", 0o000); b.folder.file("in/locked", "l"); b.folder.lock("in/locked"); b.folder.folder("out")
        #expect(b.worker.perform(.rename(b.p("in/secret"), to: "secret2")).problems == [], "alone it goes")
        let o = b.worker.perform(.move([b.p("in/secret2"), b.p("in/locked")], to: b.p("out")), loosen: { _ in true })
        #expect(o.problems == [], "\(o)")
    }
    @Test func mergingAFolderWithALockedFile() {
        b.folder.file("in/dir/a", "a"); b.folder.file("in/dir/b", "b"); b.folder.lock("in/dir/b"); b.folder.file("out/dir/c", "c")
        var asked: [Held] = []
        let o = b.worker.perform(.move([b.p("in/dir")], to: b.p("out")), ask: { _ in (.merge, false) }, loosen: { asked.append($0); return true })
        #expect(o.problems == [] && !asked.isEmpty, "asked \(asked): \(o)")
    }
    @Test func mergingAReadOnlyFolder() {
        b.folder.file("in/dir/a", "a"); b.folder.mode("in/dir", 0o555); b.folder.file("out/dir/c", "c")
        var asked: [Held] = []
        let o = b.worker.perform(.move([b.p("in/dir")], to: b.p("out")), ask: { _ in (.merge, false) }, loosen: { asked.append($0); return true })
        #expect(o.problems == [] && !asked.isEmpty, "asked \(asked): \(o)")
    }
    @Test func emptyAndForeignLists() throws {
        b.folder.file("in/e", "e")
        runTool("/bin/chmod", ["+a", "everyone deny delete", b.p("in/e")], in: b.path)
        runTool("/bin/chmod", ["-a", "everyone deny delete", b.p("in/e")], in: b.path)
        let text = try b.worker.hand.accessList("e", in: Folder(b.p("in")))
        #expect(!AccessList.isProtecting(text), "empty list: \(text.debugDescription)")
        // A user this Mac doesn't know, and entries that are inherited.
        b.folder.file("in/f", "f"); b.folder.protect("in/f", also: "user:12345678-1234-1234-1234-123456789ABC:::allow,inherited:read\n")
        let before = b.folder.hold("in/f")
        #expect(before.contains("inherited"), "\(before)")
        let o = b.worker.perform(.rename(b.p("in/f"), to: "g"), loosen: { _ in true })
        #expect(o.problems == [] && b.folder.hold("in/g") == before, "\(o) \(b.folder.hold("in/g"))")
    }
    @Test func aFolderThatForbidsTakingThingsOut() {
        b.folder.file("in/dir/a", "a"); b.folder.folder("out")
        runTool("/bin/chmod", ["+a", "everyone deny delete_child", b.p("in/dir")], in: b.path)
        defer { runTool("/bin/chmod", ["-N", b.p("in/dir")], in: b.path) }
        var asked: [Held] = []
        let o = b.worker.perform(.move([b.p("in/dir/a")], to: b.p("out")), loosen: { asked.append($0); return true })
        #expect(o.problems == [] , "asked \(asked): \(o)")
    }
    @Test func aYesAboutOneIsNotAYesAboutWhatIsInAnother() {
        b.folder.file("in/plan.txt", "p"); b.folder.lock("in/plan.txt"); b.folder.file("in/big/keep", "k"); b.folder.lock("in/big/keep")
        var asked: [Held] = []
        let o = b.worker.perform(.deleteForGood([b.p("in/plan.txt"), b.p("in/big")]), loosen: { asked.append($0); return true })
        #expect(asked.contains { !$0.inside.isEmpty }, "asked only \(asked), and gone is \(b.tree("in")) \(o.count)")
    }
    @Test func aLockedLink() {
        b.folder.folder("in"); b.folder.link("in/l", to: "/nowhere"); b.folder.lock("in/l")
        #expect(b.worker.perform(.trash([b.p("in/l")]), loosen: { _ in true }).problems == [])
        #expect(b.worker.undo()?.problems == [] && b.folder.hold("in/l").hasPrefix("locked"))
    }
    /// All notes are read once, not once for each item.
    @Test func puttingManyBackIsQuick() {
        home()
        for i in 0..<600 { b.folder.file("in/\(i)", "") }
        #expect(b.worker.perform(.trash((0..<600).map { b.p("in/\($0)") })).problems == [])
        func time(_ work: () -> Void) -> Double { let start = DispatchTime.now(); work(); return Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9 }
        let once = time { _ = b.worker.allLost() }
        let all = time { #expect(b.worker.perform(.putBack((0..<600).map { PutBack(b.p(".Trash/\($0)"), to: b.p("in/\($0)"), makesFolder: false) }), loosen: { _ in true }).problems == []) }
        // Reading them for each item would take 1200 times as long as reading them once.
        #expect(all < max(once * 300, 5), "\(once) and \(all)")
    }
    /// Before, it was found halfway through the deletion only.
    @Test func protectedInAReadOnlyFolderIsSeenFirst() {
        for name in ["a", "b", "shut/keep"] { b.folder.file("in/dir/" + name, name) }
        b.folder.protect("in/dir/shut/keep"); b.folder.mode("in/dir/shut", 0o555)
        #expect(b.worker.perform(.deleteForGood([b.p("in/dir")])).problems.map(\.trouble) == [.protected] && b.folder.text("in/dir/a") == "a")
        var asked: [Held] = []
        #expect(b.worker.perform(.deleteForGood([b.p("in/dir")]), loosen: { asked.append($0); return true }).problems == [] && asked == [Held(inside: [b.p("in/dir")])] && b.tree("in") == ["": "folder"])
    }
    @Test func theTrashItselfStays() {
        let home = NSHomeDirectory()
        for path in [home + "/.Trash", "/Volumes/Disk/.Trashes", "/Volumes/Disk/.Trashes/501"] { #expect(!Worker.belongsToUser(path), "\(path)") }
        for path in [home + "/.Trash/x", "/Volumes/Disk/.Trashes/501/x", "/Volumes/Disk/x"] { #expect(Worker.belongsToUser(path), "\(path)") }
    }
    @Test func notesOfTheLastVersionAreRead() throws {
        let line = try JSONDecoder().decode(Step.self, from: Data(#"{"removed":{"_0":"/a","twin":"/b"}}"#.utf8))
        #expect(line == .removed("/a", twin: "/b"))
    }
}

@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct SeventeenthReviewDiskTests {
    @Test func toExFATAndBack() {
        let (b, disk) = Bench.withDisk("ExFAT")
        defer { disk.takeAway() }
        b.folder.file("in/Music/song.txt", "song"); b.folder.protect("in/Music")
        let start = b.folder.hold("in/Music")
        #expect(b.worker.perform(.move([b.p("in/Music")], to: disk.path), loosen: { _ in true }).problems == [])
        #expect(b.worker.undo()?.problems == [] && b.folder.hold("in/Music") == start, "\(b.folder.hold("in/Music"))")
    }
    @Test func toAPFSAndBackWithAnotherEntry() {
        let (b, disk) = Bench.withDisk("APFS")
        defer { disk.takeAway() }
        b.folder.file("in/Music/song.txt", "song"); b.folder.protect("in/Music", also: TestFolder.friend); b.folder.folder("in/Music/deep"); b.folder.protect("in/Music/deep")
        let start = [b.folder.hold("in/Music"), b.folder.hold("in/Music/deep")]
        #expect(b.worker.perform(.move([b.p("in/Music")], to: disk.path), loosen: { _ in true }).problems == [])
        #expect(b.worker.undo()?.problems == [])
        let now = [b.folder.hold("in/Music"), b.folder.hold("in/Music/deep")]
        #expect(now == start, "\(now)")
    }
    @Test func aDiskThatCanOnlyBeRead() {
        let b = Bench(), disk = SmallDisk(b, "APFS")
        b.folder.file("disk/dir/a", "a"); b.folder.folder("out")
        disk.takeAway()
        func tool(_ a: [String]) -> String {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil"); p.arguments = a; p.standardOutput = pipe; p.standardError = pipe
            try! p.run()
            let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            return String(decoding: d, as: UTF8.self)
        }
        let said = tool(["attach", "-readonly", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", b.p("disk"), b.p("disk.dmg")])
        let device = said.split(separator: "\n").first?.split(separator: " ").first.map(String.init) ?? ""
        defer { if device.hasPrefix("/dev/disk") { _ = tool(["detach", device]) } }
        var asked: [Held] = []
        let o = b.worker.perform(.trash([b.p("disk/dir/a")]), loosen: { asked.append($0); return true })
        #expect(asked.isEmpty, "asked \(asked), then: \(o)")
    }
}
