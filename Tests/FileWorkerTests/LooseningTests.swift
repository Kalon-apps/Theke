import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// Folders of Home that nobody may delete, as macOS makes them: after a yes they go to the Trash, and come back as they were.
@Suite struct ProtectedFolderTests {
    let b = Bench()
    init() {
        b.folder.file("in/Music/song.txt", "song"); b.folder.file("in/plain.txt", "plain"); b.folder.folder("in/Desktop")
        b.folder.protect("in/Music", also: TestFolder.friend); b.folder.protect("in/Desktop")
    }
    private func trash(_ names: String..., asked: UnsafeMutablePointer<[Held]>? = nil, yes: Bool = true) -> Outcome {
        nonisolated(unsafe) let asked = asked
        return b.worker.perform(.trash(names.map { b.p("in/" + $0) }), loosen: { asked?.pointee.append($0); return yes })
    }

    @Test func itIsAskedOnceForAllAndOnlyThatEntryIsTakenOff() {
        let start = b.folder.hold("in/Music"), tree = b.tree("in")
        #expect(start.contains("deny:delete") && start.contains("allow:"))
        var asked: [Held] = []
        let o = trash("plain.txt", "Music", "Desktop", asked: &asked)
        #expect(o.problems == [] && o.count == 3 && b.tree("in") == ["": "folder"], "\(o)")
        #expect(asked == [Held(protected: [b.p("in/Music"), b.p("in/Desktop")])])
        #expect(!b.folder.hold("trash/Music").contains("deny:delete") && b.folder.hold("trash/Music").contains("allow:"), "the other entry stays")
        #expect(b.worker.undo()?.problems == [] && b.tree("in") == tree)
        #expect(b.folder.hold("in/Music") == start && b.folder.hold("in/Desktop").contains("deny:delete"))
        #expect(b.worker.redo()?.problems == [] && b.folder.text("trash/Music/song.txt") == "song" && !b.folder.hold("trash/Music").contains("deny:delete"))
        #expect(b.worker.undo()?.problems == [] && b.folder.hold("in/Music") == start && b.leftovers.isEmpty)
    }
    @Test func aNoChangesNothing() {
        let start = b.folder.hold("in/Music"), tree = b.tree("in"), o = trash("plain.txt", "Music", yes: false)
        #expect(o.isStopped && o.count == 0 && o.problems == [] && b.tree("in") == tree && b.folder.hold("in/Music") == start && !b.worker.canUndo)
    }
    @Test func whatNothingHoldsIsNotAskedAbout() {
        var asked: [Held] = []
        #expect(trash("plain.txt", asked: &asked).problems == [] && asked.isEmpty)
    }
    @Test func withoutAnAnswerItSaysWhatKeepsIt() {
        #expect(b.worker.perform(.trash([b.p("in/Music")])).problems == [.init(name: "Music", trouble: .protected)])
        #expect(!Trouble.protected.reason.contains("permission"))
    }
    @Test func whenItStaysAfterAllItIsProtectedAgain() {
        let start = b.folder.hold("in/Music")
        for trouble in [Trouble.noTrash, .full] {
            b.trash.trouble = trouble
            #expect(trash("Music").problems == [.init(name: "Music", trouble: trouble)] && b.folder.hold("in/Music") == start && !b.worker.canUndo)
        }
    }
    @Test func anUndoThatIsNotPossibleLeavesItInTheTrashAsItIs() {
        _ = trash("Music")
        b.folder.folder("in/Music")
        let there = b.folder.hold("trash/Music")
        #expect(b.worker.undo()?.problems.map(\.trouble) == [.taken] && b.folder.hold("trash/Music") == there && b.folder.text("trash/Music/song.txt") == "song")
    }
}

/// The same through "Put Back", in a made-up Home with a Trash of its own.
@Suite struct ProtectedPutBackTests {
    let b = Bench()
    init() {
        b.folder.remove("trash"); b.trash = StandInTrash(b.p(".Trash"))
        b.folder.file("Music/song.txt", "song"); b.folder.file("Movies/film.txt", "film")
        b.folder.protect("Music", also: TestFolder.friend)
    }
    private func back(_ names: [String], ask: Conflict.Answer = .stop) -> Outcome {
        let paths = names.map { b.p(".Trash/" + $0) }, origins = b.worker.origins(paths)
        return b.worker.perform(.putBack(paths.compactMap { path in origins[path].map { PutBack(path, to: $0, makesFolder: false) } }), ask: { _ in (ask, false) })
    }

    @Test func aFolderOfHomeComesBackWithItsProtection() {
        let start = b.folder.hold("Music")
        #expect(b.worker.perform(.trash([b.p("Movies"), b.p("Music")]), loosen: { _ in true }).problems == [])
        let o = back(["Movies", "Music"])
        #expect(o.problems == [] && o.count == 2 && b.folder.text("Movies/film.txt") == "film" && b.folder.text("Music/song.txt") == "song", "\(o)")
        #expect(b.folder.hold("Music") == start && b.folder.hold("Movies") == "755")
        #expect(b.worker.undo()?.problems == [] && b.folder.text(".Trash/Music/song.txt") == "song" && !b.folder.hold(".Trash/Music").contains("deny:delete"))
        #expect(b.worker.redo()?.problems == [] && b.folder.hold("Music") == start)
    }
    @Test func besideANewOne() {
        let start = b.folder.hold("Music")
        _ = b.worker.perform(.trash([b.p("Music")]), loosen: { _ in true })
        b.folder.file("Music/new.txt", "new")
        #expect(back(["Music"], ask: .keepBoth).problems == [] && b.folder.text("Music 2/song.txt") == "song" && b.folder.hold("Music 2") == start && b.folder.hold("Music") == "755")
    }
    @Test func afterATripThroughUndoAndRedo() {
        let start = b.folder.hold("Music")
        _ = b.worker.perform(.trash([b.p("Music")]), loosen: { _ in true }); _ = b.worker.undo(); _ = b.worker.redo()
        #expect(back(["Music"]).problems == [] && b.folder.hold("Music") == start)
    }
    @Test func onlyWhatWasOurs() {
        _ = b.worker.perform(.trash([b.p("Music")]), loosen: { _ in true })
        // Another folder of that name, as the Finder would leave it there.
        b.folder.remove(".Trash/Music"); b.folder.file(".Trash/Music/other.txt", "other")
        #expect(b.worker.perform(.putBack([PutBack(b.p(".Trash/Music"), to: b.p("Music"), makesFolder: false)])).problems == [] && b.folder.hold("Music") == "755")
    }
}

/// The program ends before every single step. Whatever was reached: the folder is at home and protected, or in the Trash and comes back protected.
@Suite struct LooseningCrashTests {
    /// Locked, protected and in a read-only folder, all at once.
    @Test(arguments: ["trash", "move", "rename", "delete", "undo trash", "undo move", "undo rename", "redo trash", "redo move", "redo rename"]) func heldInEveryWay(what: String) {
        let words = what.split(separator: " ").map(String.init), kind = words.last!
        for step in 1...300 {
            let b = Bench()
            b.folder.file("shut/a.txt", "a"); b.folder.file("shut/dir/b.txt", "b"); b.folder.folder("out")
            b.folder.lock("shut/a.txt"); b.folder.protect("shut/dir", also: TestFolder.friend); b.folder.lock("shut/dir"); b.folder.mode("shut", 0o555)
            func state() -> [String: String] { ["shut", "shut/a.txt", "shut/dir", "shut/dir/b.txt"].reduce(into: [:]) { $0[$1] = b.folder.hold($1) } }
            let start = state(), paths = [b.p("shut/a.txt"), b.p("shut/dir")], named = [paths[0], "dir", paths[1], "a.txt"]
            if words.count == 2 {
                let change: Change = kind == "trash" ? .trash(paths) : kind == "move" ? .move(paths, to: b.p("out")) : .renameMany([Renaming(paths[0], to: "dir"), Renaming(paths[1], to: "a.txt")])
                #expect(b.worker.perform(change, loosen: { _ in true }).problems == [])
                if words[0] == "redo" { #expect(b.worker.undo()?.problems == [] && state() == start) }
            }
            let ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", words[0], "loosen", b.p("out")] + (words[0] == "rename" ? named : paths))
            let again = Bench.worker(b.p("notes"), b.trash, b.path)
            _ = again.recover()
            #expect(again.recover().isEmpty && b.leftovers.isEmpty && b.folder.hold("shut") == "555", "\(what), step \(step)")
            if words[0] == "delete" {
                // Each is whole, and held as it was, or gone.
                for path in ["shut/a.txt", "shut/dir"] { #expect([start[path], "not there"].contains(b.folder.hold(path)), "\(what), step \(step): \(path)") }
                #expect(b.folder.hold("shut/dir") == "not there" || b.folder.text("shut/dir/b.txt") == "b")
            } else {
                for _ in 0..<4 { guard let o = again.undo() else { break }; #expect(o.problems == [], "\(what), step \(step): \(o)") }
                #expect(state() == start && b.folder.text("shut/a.txt") == "a" && b.folder.text("shut/dir/b.txt") == "b", "\(what), step \(step), was killed: \(ended == nil): \(state())")
                #expect(b.folder.hold("shut") == "555")
            }
            if let ended { #expect(ended == 0 && step > 6, "\(what) needs \(step) steps"); return }
        }
        Issue.record("it never came to an end")
    }
    @Test(arguments: ["trash", "undo", "redo", "putBack"]) func endedBeforeEveryStep(what: String) {
        for step in 1...200 {
            let b = Bench()
            b.folder.remove("trash"); b.trash = StandInTrash(b.p(".Trash"))
            b.folder.file("Music/song.txt", "song")
            b.folder.protect("Music", also: TestFolder.friend)
            let start = b.folder.hold("Music"), there = b.p(".Trash/Music")
            if what != "trash" { _ = b.worker.perform(.trash([b.p("Music")]), loosen: { _ in true }) }
            if what == "redo" { _ = b.worker.undo() }
            let ended = CrashTests.run([b.path, b.p("notes"), b.p(".Trash"), "\(step)", what, "loosen", b.p("in")] + (what == "putBack" ? [there] : []) + [b.p("Music")])
            let again = Bench.worker(b.p("notes"), b.trash, b.path)
            again.home = b.path
            _ = again.recover()
            #expect(again.recover().isEmpty && b.leftovers.isEmpty, "\(what), step \(step)")
            let isHome = b.folder.text("Music/song.txt") == "song", isInTrash = b.folder.text(".Trash/Music/song.txt") == "song"
            #expect(isHome != isInTrash, "\(what), step \(step)")
            if isHome { #expect(b.folder.hold("Music") == start, "\(what), step \(step): at home") } else {
                #expect(!b.folder.hold(".Trash/Music").contains("deny:delete"), "\(what), step \(step): in the Trash")
                if step % 2 == 0, again.canUndo { #expect(again.undo()?.problems == [], "\(what), step \(step)") } else {
                    #expect(again.origins([there]) == [there: b.p("Music")] && again.perform(.putBack([PutBack(there, to: b.p("Music"), makesFolder: false)])).problems == [], "\(what), step \(step)")
                }
                #expect(b.folder.hold("Music") == start && b.folder.text("Music/song.txt") == "song", "\(what), step \(step): back again")
            }
            if let ended { #expect(ended == 0 && step > 4, "\(what) needs \(step) steps"); return }
        }
        Issue.record("it never came to an end")
    }
}

/// The same yes for locks, read-only folders and protected folders, whatever is done with them.
@Suite struct LooseningTests {
    let b = Bench()
    init() {
        b.folder.file("in/Music/song.txt", "song"); b.folder.protect("in/Music", also: TestFolder.friend)
        b.folder.file("in/locked.txt", "locked"); b.folder.lock("in/locked.txt")
        b.folder.file("in/both/x.txt", "x"); b.folder.protect("in/both"); b.folder.lock("in/both")
        b.folder.file("shut/a.txt", "a"); b.folder.file("shut/deep/b.txt", "b"); b.folder.lock("shut/a.txt"); b.folder.mode("shut", 0o555)
        b.folder.folder("out")
    }
    static let all = ["in/Music", "in/locked.txt", "in/both", "shut/a.txt", "shut/deep"], folders = ["in", "shut"]
    /// All that matters: what is where, and what holds it.
    private func state() -> [String: String] {
        var all: [String: String] = [:]
        for place in ["in", "out", "shut", "trash"] { for (path, what) in b.tree(place) { all[place + path] = what.prefix { $0 != " " } + " " + (b.folder.text(place + path) ?? "") + " " + b.folder.hold(place + path) } }
        // The folder that was made for the others, thrown away again.
        return all.filter { $0.key != "trash/new" }
    }
    private static func held(_ b: Bench) -> Held { Held(protected: ["in/Music", "in/both"].map(b.p), locked: ["in/locked.txt", "in/both", "shut/a.txt"].map(b.p), readOnly: [b.p("shut")]) }

    @Test(arguments: ["trash", "move", "rename", "gather"]) func thereAndBack(what: String) {
        let start = state(), paths = Self.all.map(b.p)
        let change: Change = switch what {
        case "trash": .trash(paths)
        case "move": .move(paths, to: b.p("out"))
        case "gather": .gather(paths, in: b.p("out"), name: "new")
        default: .renameMany(paths.map { Renaming($0, to: "new " + ($0 as NSString).lastPathComponent) })
        }
        var asked: [Held] = []
        #expect(b.worker.perform(change, loosen: { asked.append($0); return false }).isStopped && state() == start && !b.worker.canUndo)
        let o = b.worker.perform(change, loosen: { asked.append($0); return true })
        #expect(o.problems == [] && o.count >= paths.count && b.leftovers.isEmpty, "\(o)")
        #expect(asked == [Self.held(b), Self.held(b)], "one question for all")
        #expect(b.folder.hold("shut") == "555", "the folder is as it was")
        let after = state(), place = what == "trash" ? "trash/" : what == "move" ? "out/" : what == "gather" ? "out/new/" : "in/new "
        if what == "trash" { #expect(!b.folder.hold("trash/both").contains("locked") && !b.folder.hold("trash/both").contains("deny") && b.folder.hold("trash/locked.txt") == "644") } else {
            #expect(b.folder.hold(place + "Music") == start["in/Music"]!.dropFirst(8) && b.folder.hold(place + "both").hasPrefix("locked") && b.folder.hold(place + "locked.txt") == "locked 644", "it is held at its new place too")
        }
        #expect(b.worker.undo()?.problems == [] && state() == start)
        #expect(b.worker.redo()?.problems == [] && state() == after)
        #expect(b.worker.undo()?.problems == [] && state() == start && b.leftovers.isEmpty)
    }
    @Test func renamingOne() {
        let start = state()
        var asked: [Held] = []
        #expect(b.worker.perform(.rename(b.p("in/both"), to: "BOTH"), loosen: { asked.append($0); return true }).problems == [])
        #expect(asked == [Held(protected: [b.p("in/both")], locked: [b.p("in/both")])] && b.folder.hold("in/BOTH") == start["in/both"]!.dropFirst(8))
        #expect(b.worker.undo()?.problems == [] && state() == start)
    }
    @Test func deletingPermanently() {
        var asked: [Held] = []
        let o = b.worker.perform(.deleteForGood(Self.all.map(b.p)), loosen: { asked.append($0); return true })
        #expect(o.problems == [] && o.count == 5 && asked == [Self.held(b)] && b.tree("in") == ["": "folder"] && b.tree("shut") == ["": "folder"] && b.folder.hold("shut") == "555", "\(o)")
        #expect(b.worker.undo()?.problems.map(\.trouble) == [.gone])
    }
    /// Something deep inside is found only on the way, before anything has gone.
    @Test(arguments: [true, false]) func whatIsHeldInsideIsAskedAboutBeforeAnythingGoes(yes: Bool) {
        b.folder.file("in/dir/one/a", "a"); b.folder.file("in/dir/two/b", "b"); b.folder.lock("in/dir/one/a"); b.folder.protect("in/dir/two")
        b.folder.file("in/last/c", "c"); b.folder.lock("in/last/c"); b.folder.file("in/plain", "p")
        let start = state()
        #expect(b.worker.held([b.p("in/dir"), b.p("in/plain")], inside: true) == Held(inside: [b.p("in/dir")]))
        var asked: [Held] = []
        let o = b.worker.perform(.deleteForGood(["in/dir", "in/plain", "in/last"].map(b.p)), loosen: { asked.append($0); return yes })
        #expect(asked == [Held(inside: ["in/dir", "in/last"].map(b.p))], "once, for both: \(asked)")
        if yes { #expect(o.problems == [] && o.count == 3 && !b.tree("in").keys.contains { $0.hasPrefix("/dir") || $0.hasPrefix("/last") || $0 == "/plain" }, "\(o)") } else { #expect(o.isStopped && state() == start) }
        #expect(b.leftovers.isEmpty)
    }
    @Test func whatIsLockedInTheTrashCanBeDeletedThere() {
        b.folder.remove("trash"); b.trash = StandInTrash(b.p(".Trash")); b.folder.file(".Trash/dir/x", "x"); b.folder.lock(".Trash/dir/x"); b.folder.file(".Trash/y", "y"); b.folder.lock(".Trash/y")
        let c = b.worker.trashContents([b.p(".Trash")])
        #expect(c.held == Held(locked: [b.p(".Trash/y")], inside: [b.p(".Trash/dir")]))
        #expect(b.worker.perform(.emptyTrash(c.paths), loosen: c.held.covers).problems == [] && b.tree(".Trash") == ["": "folder"])
    }
    @Test func backIntoAReadOnlyFolderIsAskedToo() {
        b.folder.remove("trash"); b.trash = StandInTrash(b.p(".Trash"))
        let start = b.folder.hold("shut/a.txt"), there = b.p(".Trash/a.txt")
        _ = b.worker.perform(.trash([b.p("shut/a.txt")]), loosen: { _ in true })
        var asked: [Held] = []
        #expect(b.worker.perform(.putBack([PutBack(there, to: b.p("shut/a.txt"), makesFolder: false)]), loosen: { asked.append($0); return true }).problems == [])
        #expect(asked == [Held(readOnly: [b.p("shut")])] && b.folder.hold("shut/a.txt") == start && b.folder.hold("shut") == "555")
    }
    @Test func nothingIsPutIntoAReadOnlyFolderUnasked() {
        let start = state()
        #expect(b.worker.perform(.move([b.p("in/locked.txt")], to: b.p("shut")), loosen: { _ in true }).problems == [.init(name: "locked.txt", trouble: .noPermission)] && state() == start)
    }
    @Test func theReasonIsSaid() {
        func why(_ change: Change) -> [Trouble] { b.worker.perform(change).problems.map(\.trouble) }
        for path in ["in/Music", "in/locked.txt", "shut/deep"].map(b.p) {
            let wanted: Trouble = path.hasSuffix("Music") ? .protected : path.hasSuffix("txt") ? .locked : .folderReadOnly
            #expect(why(.trash([path])) == [wanted] && why(.move([path], to: b.p("out"))) == [wanted] && why(.rename(path, to: "z")) == [wanted] && why(.deleteForGood([path])) == [wanted], "\(path)")
            #expect(!wanted.reason.contains("permission"))
        }
    }
    @Test func aProtectedOneIsNotOfferedForReplacing() {
        b.folder.file("out/Music/other", "o")
        var offered: Bool?
        _ = b.worker.perform(.move([b.p("out/Music")], to: b.p("in")), ask: { offered = $0.canReplace; return (.stop, false) })
        #expect(offered == false)
    }
}

/// To another disk and back.
@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct LooseningDiskTests {
    @Test(arguments: ["APFS", "HFS+", "ExFAT"]) func moved(system: String) {
        let (b, disk) = Bench.withDisk(system)
        defer { disk.takeAway() }
        b.folder.file("in/Music/song.txt", "song"); b.folder.file("in/Music/deep/x", "x"); b.folder.lock("in/Music/deep/x"); b.folder.protect("in/Music"); b.folder.lock("in/Music"); b.folder.mode("in", 0o555)
        b.folder.folder("disk/out")
        func state() -> [String] { ["in", "in/Music", "in/Music/song.txt", "in/Music/deep", "in/Music/deep/x"].map { b.folder.hold($0) } }
        let start = state(), paths = [b.p("in/Music")]
        #expect(b.worker.perform(.move(paths, to: b.p("disk/out"))).problems.map(\.trouble) == [.locked] && state() == start && b.leftovers.isEmpty)
        let o = b.worker.perform(.move(paths, to: b.p("disk/out")), loosen: { _ in true })
        #expect(o.problems == [] && b.folder.text("disk/out/Music/song.txt") == "song" && b.tree("in") == ["": "folder"] && b.folder.hold("in") == "555" && b.leftovers.isEmpty, "\(o)")
        if system != "ExFAT" { #expect(b.folder.hold("disk/out/Music") == start[1], "\(system)") }
        let undone = b.worker.undo()
        #expect(undone?.problems == [] && b.folder.text("in/Music/song.txt") == "song" && b.folder.hold("disk/out/Music") == "not there" && b.leftovers.isEmpty, "\(system): \(String(describing: undone)) \(b.leftovers) \(b.folder.hold("disk/out/Music"))")
        if system != "ExFAT" { #expect(state() == start, "\(system)"); #expect(b.worker.redo()?.problems == [] && b.folder.hold("disk/out/Music") == start[1]) }
    }
}

/// The same, ended before every step. All is whole and held as it was, on one of the two disks.
@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct LooseningDiskCrashTests {
    @Test(arguments: ["move", "undo"]) func ended(what: String) {
        let (b, disk) = Bench.withDisk("APFS")
        defer { disk.takeAway() }
        func state(_ place: String) -> [String] { ["", "/song.txt", "/deep", "/deep/x"].map { b.folder.hold(place + "/Music" + $0) } }
        for step in 1...200 {
            for old in ["shut", "disk/out", "notes"] where access(b.p(old), F_OK) == 0 { b.folder.mode(old, 0o755); b.folder.loosenAll(old); b.folder.remove(old) }
            b.folder.folder("disk/out")
            b.folder.file("shut/Music/song.txt", "song"); b.folder.file("shut/Music/deep/x", "x"); b.folder.lock("shut/Music/deep/x"); b.folder.protect("shut/Music/deep")
            b.folder.protect("shut/Music", also: TestFolder.friend); b.folder.lock("shut/Music"); b.folder.mode("shut", 0o555)
            let start = state("shut"), paths = [b.p("shut/Music")], first = Bench.worker(b.p("notes"), b.trash, b.path)
            if what == "undo" { #expect(first.perform(.move(paths, to: b.p("disk/out")), loosen: { _ in true }).problems == []) }
            let ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", what, "loosen", b.p("disk/out")] + paths)
            let again = Bench.worker(b.p("notes"), b.trash, b.path)
            _ = again.recover()
            #expect(again.recover().isEmpty && b.leftovers.isEmpty && b.folder.hold("shut") == "555", "\(what), step \(step): \(b.leftovers)")
            for _ in 0..<4 { guard let o = again.undo() else { break }; #expect(o.problems == [], "\(what), step \(step): \(o)") }
            #expect(state("shut") == start && b.folder.text("shut/Music/song.txt") == "song" && b.folder.hold("disk/out/Music") == "not there", "\(what), step \(step): \(state("shut"))")
            if let ended { #expect(ended == 0 && step > 10, "\(what) needs \(step) steps"); return }
        }
        Issue.record("it never came to an end")
    }
}

/// With the Trash of macOS itself, on a made-up disk that has one of its own.
@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct RealTrashOnADiskTests {
    @Test func aProtectedFolderGoesAndComesBack() throws {
        let (b, disk) = Bench.withDisk("APFS")
        defer { disk.takeAway() }
        rmdir(disk.path + "/trash")
        b.folder.file("disk/home/Music/song.txt", "song"); b.folder.file("disk/home/Movies/film.txt", "film"); b.folder.protect("disk/home/Music", also: TestFolder.friend)
        // Never the real one: only when macOS itself says that the Trash for this place is on this disk.
        let trash = try FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: URL(fileURLWithPath: disk.path + "/home"), create: true)
        guard let real = realpath(trash.path, nil).map({ path in defer { free(path) }; return String(cString: path) }), real.hasPrefix(b.path + "/disk/") else { Issue.record("its Trash is elsewhere"); return }
        let start = b.folder.hold("disk/home/Music"), names = ["Music", "Movies"].map { b.p("disk/home/" + $0) }
        let worker = Bench.worker(b.p("notes"), MacTrash(), b.path)
        worker.home = b.path
        #expect(worker.perform(.trash([names[0]])).problems == [.init(name: "Music", trouble: .protected)], "macOS refuses it as well")
        #expect(worker.perform(.trash(names), loosen: { $0 == Held(protected: [names[0]]) }).problems == [])
        #expect(b.tree("disk/home") == ["": "folder"] && b.folder.text(String((real + "/Music/song.txt").dropFirst(b.path.count + 1))) == "song")
        #expect(worker.undo()?.problems == [] && b.folder.hold("disk/home/Music") == start && b.folder.text("disk/home/Movies/film.txt") == "film")
        _ = worker.redo()
        let paths = ["Music", "Movies"].map { real + "/" + $0 }, origins = worker.origins(paths)
        #expect(origins.count == 2 && worker.perform(.putBack(paths.compactMap { p in origins[p].map { PutBack(p, to: $0, makesFolder: false) } })).problems == [])
        #expect(b.folder.hold("disk/home/Music") == start && b.folder.text("disk/home/Music/song.txt") == "song" && b.folder.text("disk/home/Movies/film.txt") == "film")
    }
    @Test func lockedAndReadOnly() throws {
        let (b, disk) = Bench.withDisk("APFS")
        defer { disk.takeAway() }
        rmdir(disk.path + "/trash")
        b.folder.file("disk/shut/a.txt", "a"); b.folder.lock("disk/shut/a.txt"); b.folder.file("disk/shut/dir/b", "b"); b.folder.mode("disk/shut", 0o555)
        let trash = try FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: URL(fileURLWithPath: disk.path + "/shut"), create: true)
        guard let real = realpath(trash.path, nil).map({ path in defer { free(path) }; return String(cString: path) }), real.hasPrefix(b.path + "/disk/") else { Issue.record("its Trash is elsewhere"); return }
        let worker = Bench.worker(b.p("notes"), MacTrash(), b.path), paths = ["a.txt", "dir"].map { b.p("disk/shut/" + $0) }
        worker.home = b.path
        #expect(worker.perform(.trash(paths), loosen: { _ in true }).problems == [])
        #expect(b.tree("disk/shut") == ["": "folder"] && b.folder.hold("disk/shut") == "555")
        #expect(worker.undo()?.problems == [] && b.folder.hold("disk/shut/a.txt") == "locked 644" && b.folder.text("disk/shut/dir/b") == "b" && b.folder.hold("disk/shut") == "555")
    }
}
