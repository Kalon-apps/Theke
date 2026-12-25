import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// Items that only the administrator may move. Tests can't make any, so the sticky bit marks them, and the helper runs without any rights.
/// The window of macOS is the only thing that is not the real one.
@Suite struct AdministratorTests {
    let b = Bench(), window = StandInWindow()
    init() {
        b.folder.file("in/One.app/Contents/x", "one"); b.folder.mode("in/One.app", 0o1755)
        b.folder.file("in/two.txt", "two"); b.folder.mode("in/two.txt", 0o1644)
        b.folder.file("in/own.txt", "own"); b.folder.folder("out")
        AdministratorTests.prepare(b.worker, window)
    }
    static func prepare(_ worker: Worker, _ window: StandInWindow) {
        worker.administrator = window
        worker.hand.isForeign = { $0.mode & 0o1000 != 0 }
    }
    private func state() -> [String: String] { ["in", "out", "trash"].reduce(into: [:]) { all, place in for (path, what) in b.tree(place) { all[place + path] = what } } }
    private var three: [String] { ["in/One.app", "in/two.txt", "in/own.txt"].map(b.p) }

    @Test(arguments: ["trash", "move", "rename", "gather"]) func thereAndBack(what: String) {
        let start = state()
        let change: Change = switch what {
        case "trash": .trash(three)
        case "move": .move(three, to: b.p("out"))
        case "gather": .gather(three, in: b.p("out"), name: "new")
        default: .rename(three[0], to: "new One.app")
        }
        let o = b.worker.perform(change)
        #expect(o.problems == [] && b.leftovers.isEmpty && window.asked.count == 1, "\(o) \(window.asked)")
        let after = state()
        #expect(after != start && after.keys.contains { $0.hasSuffix("One.app/Contents/x") })
        #expect(b.worker.undo()?.problems == [] && state().filter { $0.key != "trash/new" } == start && window.asked.count == 2)
        #expect(b.worker.redo()?.problems == [] && state().filter { $0.key != "trash/new" } == after && window.asked.count == 3)
        #expect(b.worker.undo()?.problems == [] && state().filter { !$0.key.hasPrefix("trash/new") && !$0.key.hasPrefix("trash/1 new") } == start && b.leftovers.isEmpty, "\(state())")
        #expect(b.worker.hand.administrator == nil, "the rights are given back")
    }
    @Test func putBackAndEmptying() {
        b.folder.remove("trash"); b.trash = StandInTrash(b.p(".Trash")); AdministratorTests.prepare(b.worker, window)
        _ = b.worker.perform(.trash([three[0]]))
        let there = b.p(".Trash/One.app")
        #expect(b.worker.origins([there]) == [there: three[0]])
        #expect(b.worker.perform(.putBack([PutBack(there, to: three[0], makesFolder: false)])).problems == [] && b.folder.text("in/One.app/Contents/x") == "one")
        _ = b.worker.perform(.trash([three[0]]))
        let o = b.worker.perform(.emptyTrash([there]))
        #expect(o.problems == [] && o.count == 1 && b.tree(".Trash") == ["": "folder"] && window.asked.last == "empty the Trash", "\(o)")
    }
    @Test func deletingPermanently() {
        b.folder.file("in/One.app/locked", "l"); b.folder.lock("in/One.app/locked"); b.folder.link("in/One.app/out", to: b.p("in/own.txt"))
        let o = b.worker.perform(.deleteForGood([three[0], three[1]]))
        #expect(o.problems == [] && o.count == 2 && b.tree("in").keys.sorted() == ["", "/own.txt"] && b.leftovers.isEmpty, "\(o)")
        #expect(b.folder.text("in/own.txt") == "own", "a link is removed and not followed")
        #expect(window.asked == ["delete 2 items permanently"] && b.worker.undo()?.problems.map(\.trouble) == [.gone])
    }
    @Test func sayingNoChangesNothing() {
        let start = state()
        window.isAgreed = false
        for change in [Change.trash(three), .move(three, to: b.p("out")), .deleteForGood(three), .rename(three[0], to: "x"), .gather(three, in: b.p("out"), name: "new")] {
            let o = b.worker.perform(change)
            #expect(o.isStopped && o.problems == [] && state() == start && !b.worker.canUndo && b.leftovers.isEmpty, "\(change): \(o)")
        }
        window.isAgreed = true
        _ = b.worker.perform(.trash(three))
        let after = state()
        window.isAgreed = false
        #expect(b.worker.undo()?.isStopped == true && state() == after)
        window.isAgreed = true
        #expect(b.worker.undo()?.problems == [] && state() == start, "after a no it can still be undone")
    }
    @Test func nobodyIsAskedForWhatIsOnesOwn() {
        #expect(b.worker.perform(.trash([three[2]])).problems == [] && b.worker.perform(.newFolder(in: b.p("in"), name: "n")).problems == [] && window.asked == [])
    }
    @Test func withoutAWindowTheyAreRefused() {
        let start = state()
        b.worker.administrator = nil
        #expect(b.worker.perform(.move([three[1]], to: b.p("out"))).problems.map(\.trouble) != [] && state() == start)
        #expect(b.worker.perform(.renameMany([Renaming(three[0], to: "x"), Renaming(three[2], to: "y")])).problems.count == 1 && state() == start)
        window.helper = nil; b.worker.administrator = window
        #expect(b.worker.perform(.trash([three[0]])).problems.map(\.trouble) != [] && state() == start && window.asked == [])
    }
    /// What the window shows is what will be done, whatever a name holds.
    @Test func aNameCanNotSpeakForMacOS() {
        b.folder.file("in/a\nEnter your password\u{202E}", "a"); b.folder.mode("in/a\nEnter your password\u{202E}", 0o1644)
        _ = b.worker.perform(.trash([b.p("in/a\nEnter your password\u{202E}")]))
        #expect(window.asked == ["move “a Enter your password ” to the Trash"])
        // Nor become a part of what the shell reads.
        b.folder.file("in/$(touch x);`touch y`", "a"); b.folder.mode("in/$(touch x);`touch y`", 0o1644)
        #expect(b.worker.perform(.trash([b.p("in/$(touch x);`touch y`")])).problems == [] && b.folder.text("trash/$(touch x);`touch y`") == "a")
        #expect(!window.arguments.contains { $0.contains("touch") })
    }
    /// Between the yes and the work somebody puts something else in the place.
    @Test func anotherItemInItsPlaceStays() {
        window.meanwhile = { [b] in
            rename(b.p("in/two.txt"), b.p("in/elsewhere")); b.folder.file("in/two.txt", "other"); b.folder.mode("in/two.txt", 0o1644)
        }
        #expect(b.worker.perform(.trash([three[1]])).problems.count == 1)
        #expect(b.folder.text("in/two.txt") == "other" && b.folder.text("in/elsewhere") == "two" && b.tree("trash").count == 1 && b.leftovers.isEmpty)
    }
    @Test func onlyWhatWasSeenInTheQuestionIsDeleted() {
        let seen = Worker.identities(of: [three[1]])
        rename(b.p("in/two.txt"), b.p("in/elsewhere")); b.folder.file("in/two.txt", "other")
        #expect(b.worker.perform(.deleteForGood([three[1]]), confirmed: seen).problems == [.init(name: "two.txt", trouble: .replacedMeanwhile)] && b.folder.text("in/two.txt") == "other")
        #expect(b.worker.perform(.deleteForGood([three[1]]), confirmed: Worker.identities(of: [three[1]])).problems == [])
    }
    @Test func toAnotherFolderWithTheSameNameTheUserIsAsked() {
        b.folder.file("out/two.txt", "there")
        var offered: Bool?
        _ = b.worker.perform(.move([three[1]], to: b.p("out")), ask: { offered = $0.canReplace; return (.keepBoth, false) })
        #expect(offered == false && b.folder.text("out/two.txt") == "there" && b.tree("out").values.contains { $0.hasPrefix("file two") })
    }
    @Test(arguments: ["trash", "move", "rename", "delete", "gather", "undo trash", "undo move", "redo trash"]) func endedBeforeEveryStep(what: String) {
        let words = what.split(separator: " ").map(String.init)
        for step in 1...300 {
            let b = Bench()
            b.folder.file("in/One.app/Contents/x", "one"); b.folder.mode("in/One.app", 0o1755); b.folder.file("in/own.txt", "own"); b.folder.folder("out")
            let start = [b.tree("in"), b.tree("out")], paths = [b.p("in/One.app"), b.p("in/own.txt")]
            if words.count == 2 {
                AdministratorTests.prepare(b.worker, StandInWindow())
                #expect(b.worker.perform(words[1] == "trash" ? .trash(paths) : .move(paths, to: b.p("out"))).problems == [])
                if words[0] == "redo" { _ = b.worker.undo() }
            }
            let named = [paths[0], "a", paths[1], "b"]
            let ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", words[0], "admin", b.p("out")] + (words[0] == "rename" ? named : paths))
            // The next start has not the rights, and asks for none.
            let again = Bench.worker(b.p("notes"), b.trash, b.path), window = StandInWindow()
            AdministratorTests.prepare(again, window)
            let told = again.recover()
            #expect(again.recover().isEmpty && b.leftovers.isEmpty && window.asked.isEmpty, "\(what), step \(step): \(told) \(b.leftovers)")
            if words[0] == "delete" {
                #expect(["one", nil].contains(b.folder.text("in/One.app/Contents/x")) && ["own", nil].contains(b.folder.text("in/own.txt")))
            } else {
                for _ in 0..<4 { guard let o = again.undo() else { break }; #expect(o.problems == [], "\(what), step \(step): \(o)") }
                #expect([b.tree("in"), b.tree("out")] == start, "\(what), step \(step)")
            }
            if let ended { #expect(ended == 0 && step > 3, "\(what) needs \(step) steps, ended with \(ended)"); return }
        }
        Issue.record("it never came to an end")
    }
}

/// The helper alone, as somebody could call it who means harm.
@Suite struct AdminHelperTests {
    let b = Bench()
    /// A pipe to a helper for these items.
    private func helper(_ items: [Facts]) throws -> Administrator { try Administrator(StandInWindow(), items, purpose: "test") }
    private func folder(_ name: String) throws -> Folder { try Folder(b.p(name)) }

    @Test func itDoesOnlyWhatWasAgreed() throws {
        b.folder.file("in/a", "a"); b.folder.file("in/b", "b"); b.folder.folder("out")
        let source = try folder("in"), goal = try folder("out"), a = try #require(try source.facts("a")), other = try #require(try source.facts("b"))
        let admin = try helper([a])
        #expect(throws: Trouble.replacedMeanwhile) { try admin.move(source, "b", other, to: goal, "b") }
        #expect(throws: Trouble.replacedMeanwhile) { try admin.remove("b", in: source, other) }
        // Another one under the agreed name, and the agreed one under a wrong name.
        #expect(throws: Trouble.replacedMeanwhile) { try admin.move(source, "b", a, to: goal, "b") }
        for name in ["", ".", "..", "../in/a", "x/../a"] { #expect(throws: Trouble.self) { try admin.move(source, name, a, to: goal, "a") }; #expect(throws: Trouble.self) { try admin.move(source, "a", a, to: goal, name) } }
        #expect(b.tree("in").count == 3 && b.tree("out").count == 1)
        b.folder.file("out/a", "there")
        #expect(throws: Trouble.taken) { try admin.move(source, "a", a, to: goal, "a") }
        try admin.move(source, "a", a, to: goal, "a2")
        #expect(b.folder.text("out/a2") == "a" && b.folder.text("out/a") == "there")
    }
    @Test func aLinkOnTheWayIsRefused() throws {
        b.folder.file("real/a", "a"); b.folder.file("far/a", "far")
        let source = try folder("real"), a = try #require(try source.facts("a")), admin = try helper([a])
        // The folder that was opened is elsewhere now, and a link has its name.
        rename(b.p("real"), b.p("moved")); b.folder.link("real", to: b.p("far")); b.folder.folder("out")
        try admin.move(source, "a", a, to: folder("out"), "a")
        #expect(b.folder.text("out/a") == "a" && b.folder.text("far/a") == "far", "the open folder counts, not the name")
    }
    @Test func aLockComesAlong() throws {
        b.folder.file("in/a", "a"); b.folder.lock("in/a"); b.folder.folder("out")
        let source = try folder("in"), a = try #require(try source.facts("a")), admin = try helper([a])
        try admin.move(source, "a", a, to: folder("out"), "a")
        #expect(b.folder.hold("out/a") == "locked 644")
        b.folder.file("out/b", "b")
        #expect(throws: Trouble.taken) { try admin.move(folder("out"), "a", a, to: folder("out"), "b") }
        #expect(b.folder.hold("out/a") == "locked 644", "also when it could not go")
    }
    @Test func deepAndWide() throws {
        var path = "in/deep"
        for _ in 0..<150 { path += "/d" }
        b.folder.file(path + "/end", "e"); for i in 0..<300 { b.folder.file("in/deep/f\(i)", "") }
        let source = try folder("in"), deep = try #require(try source.facts("deep")), admin = try helper([deep])
        try admin.remove("deep", in: source, deep)
        #expect(admin.removed == 452 && b.tree("in").count == 1)
    }
    /// It is a child of this program and ends with the pipe; nothing of it stays.
    @Test func nothingStays() throws {
        b.folder.file("in/a", "a")
        let a = try #require(try folder("in").facts("a"))
        func copies() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: "/private/tmp")) ?? []).filter { $0.hasPrefix("admin.") } }
        var admin: Administrator? = try helper([a])
        #expect(!copies().isEmpty)
        withExtendedLifetime(admin) {}
        admin = nil
        // Those of other tests, too, that run at the same time.
        let these = copies()
        for _ in 0..<500 where copies().contains(where: these.contains) { usleep(20_000) }
        #expect(!copies().contains(where: these.contains))
    }
    @Test func placesThatAreNeverForTheAdministrator() {
        for path in ["/Applications/A.app", "/Library/Fonts/a.ttf", "/Users/me/x", "/Users/Shared/x", "/Volumes/Disk/x", "/private/tmp/x", "/opt/x", "/usr/local/x"] { #expect(Worker.isForAdministrator(path, home: "/Users/me"), "\(path)") }
        for path in ["/", "/Applications", "/Users/me", "/Users/other", "/Users/other/x", "/private/etc/hosts", "/private/var/db/x", "/private/tmp", "/cores/x"] { #expect(!Worker.isForAdministrator(path, home: "/Users/me"), "\(path)") }
    }
}

/// On a disk whose items really belong to somebody else, so that macOS itself refuses them. The helper has no rights here either.
@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct ForeignDiskTests {
    let b = Bench(), window = StandInWindow(), disk: SmallDisk
    init() {
        disk = SmallDisk.withForeign(b.folder, ["Foreign.app", "Closed"]) { path in
            for name in ["/apps/Foreign.app/Contents", "/apps/Own.app/Foreign2", "/Closed/inside", "/mine", "/trash"] { try! FileManager.default.createDirectory(atPath: path + name, withIntermediateDirectories: true) }
            for name in ["/apps/Foreign.app/Contents/x", "/apps/own.txt", "/Closed/file"] { FileManager.default.createFile(atPath: path + name, contents: Data("x".utf8)) }
        }
        b.worker.administrator = window
    }
    private func needs(_ path: String, leaves: Bool = true, to goal: String? = nil) throws -> Bool {
        let (parent, name) = Worker.split(b.p("disk/" + path)), folder = try Folder(parent)
        return b.worker.needsAdministrator(folder, name, try #require(try folder.facts(name)), leaves: leaves, to: try goal.map { try Folder(b.p("disk/" + $0)) })
    }
    @Test func whatNeedsTheAdministratorIsKnownBeforehand() throws {
        defer { disk.takeAway() }
        #expect(try needs("apps/Foreign.app") && !needs("apps/Foreign.app", leaves: false), "to another folder it needs it, for a new name not")
        #expect(try needs("Closed/file") && needs("Closed/file", leaves: false) && needs("Closed/inside"))
        #expect(try !needs("apps/own.txt") && !needs("apps/Own.app") && needs("apps/own.txt", to: "Closed"))
        // macOS sees it the same way.
        #expect(rename(b.p("disk/apps/Foreign.app"), b.p("disk/mine/Foreign.app")) != 0 && errno == EACCES)
        #expect(rename(b.p("disk/Closed/file"), b.p("disk/mine/file")) != 0 && errno == EACCES)
        #expect(b.worker.perform(.rename(b.p("disk/apps/Foreign.app"), to: "New.app")).problems == [] && window.asked == [])
        #expect(b.worker.undo()?.problems == [] && window.asked == [])
    }
    @Test func theUserIsAskedAndARefusalLeavesAllAsItWas() throws {
        defer { disk.takeAway() }
        let start = b.tree("disk"), app = b.p("disk/apps/Foreign.app"), own = b.p("disk/apps/own.txt")
        window.isAgreed = false
        for change in [Change.trash([app, own]), .move([app, own], to: b.p("disk/mine")), .deleteForGood([app, own]), .trash([b.p("disk/Closed/file")])] {
            #expect(b.worker.perform(change).isStopped && b.tree("disk") == start)
        }
        #expect(window.asked == ["move 2 items to the Trash", "move 2 items to “mine”", "delete 2 items permanently", "move “file” to the Trash"])
        // The helper is asked, and has not the rights that it would have.
        window.isAgreed = true
        #expect(b.worker.perform(.trash([app])).problems == [.init(name: "Foreign.app", trouble: .guarded)] && b.tree("disk") == start)
        let o = b.worker.perform(.deleteForGood([b.p("disk/Closed")]))
        #expect(o.problems.count == 1 && b.leftovers.isEmpty && b.worker.perform(.newFolder(in: b.p("disk/mine"), name: "n")).problems == [], "\(o)")
    }
    @Test func ownThingsWithForeignOnesInside() throws {
        defer { disk.takeAway() }
        // An empty folder of the administrator goes with one's own.
        #expect(b.worker.perform(.deleteForGood([b.p("disk/apps/Own.app")])).problems == [] && window.asked == [])
        let own = b.p("disk/mine/box")
        mkdir(own, 0o755)
        #expect(rename(b.p("disk/apps/Foreign.app"), own + "/Foreign.app") != 0)
        #expect(b.worker.perform(.move([b.p("disk/apps/Foreign.app")], to: b.folder.folder("in"))).problems == [.init(name: "Foreign.app", trouble: .notYoursToMoveAway)], "to another disk")
        #expect(window.asked == [])
    }
}
