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

/// With the Trash of macOS itself, on a made-up disk that has one of its own.
@Suite(.serialized, .enabled(if: SmallDisk.areWanted)) struct RealTrashOnADiskTests {
    @Test func aProtectedFolderGoesAndComesBack() throws {
        let b = Bench(), disk = SmallDisk(b, "APFS")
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
}
