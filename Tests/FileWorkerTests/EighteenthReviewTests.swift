import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// What an independent review found. Each of these failed before it was mended.
@Suite struct EighteenthReviewTests {
    let b = Bench()
    init() { b.folder.remove("trash"); b.trash = StandInTrash(b.p(".Trash")) }
    func back(_ names: String..., replacing: Bool = false) -> Outcome {
        b.worker.perform(.putBack(names.map { PutBack(b.p(".Trash/" + $0), to: b.p("in/" + $0), makesFolder: false) }), ask: { _ in (replacing ? .replace : .stop, false) }, loosen: { _ in true })
    }

    /// The replaced item has the name in the Trash that the other one had there.
    @Test(arguments: [false, true]) func putBackThatReplacesIsUndone(isHeld: Bool) {
        b.folder.file("in/a", "old")
        if isHeld { b.folder.lock("in/a") }
        #expect(b.worker.perform(.trash([b.p("in/a")]), loosen: { _ in true }).problems == [])
        b.folder.file("in/a", "new")
        #expect(back("a", replacing: true).problems == [] && b.folder.text("in/a") == "old" && b.folder.text(".Trash/a") == "new")
        for _ in 0..<2 {
            #expect(b.worker.undo()?.problems == [] && b.folder.text("in/a") == "new" && b.tree(".Trash").count == 2 && b.folder.text(".Trash/a") == "old")
            #expect(b.worker.redo()?.problems == [] && b.folder.text("in/a") == "old" && b.folder.text(".Trash/a") == "new")
            #expect(b.folder.hold("in/a") == (isHeld ? "locked 644" : "644"))
        }
        // What held it is still known after the undo.
        #expect(b.worker.undo()?.problems == [])
        b.folder.loosenAll("in/a"); b.folder.remove("in/a")
        #expect(back("a").problems == [] && b.folder.hold("in/a") == (isHeld ? "locked 644" : "644"))
    }
    @Test(arguments: ["locked", "protected", "read-only", "locked protected", "protected read-only", "locked protected read-only"]) func aHeldFolderThatWasMergedComesBack(how: String) {
        b.folder.file("in/dir/a", "a"); b.folder.file("out/dir/c", "c")
        if how.contains("protected") { b.folder.protect("in/dir") }
        if how.contains("read-only") { b.folder.mode("in/dir", 0o555) }
        if how.contains("locked") { b.folder.lock("in/dir") }
        let start = b.folder.hold("in/dir")
        #expect(b.worker.perform(.move([b.p("in/dir")], to: b.p("out")), ask: { _ in (.merge, false) }, loosen: { _ in true }).problems == [])
        #expect(b.folder.text("out/dir/a") == "a" && !b.folder.hold(".Trash/dir").contains("locked") && !b.folder.hold(".Trash/dir").contains("deny:delete"), "loose in the Trash: \(b.folder.hold(".Trash/dir"))")
        for _ in 0..<2 {
            #expect(b.worker.undo()?.problems == [] && b.folder.text("in/dir/a") == "a" && b.folder.hold("in/dir") == start, "\(b.folder.hold("in/dir")) \(b.worker.journal.numbers.flatMap { b.worker.journal.lines($0) })")
            #expect(b.worker.redo()?.problems == [] && b.folder.text("out/dir/a") == "a")
        }
    }
    /// The program is ended before every step. After the next start and undo all is as at the beginning, and Put Back still knows what held it.
    @Test(arguments: ["move", "undo", "redo"]) func mergingEndedInTheMiddle(what: String) {
        for step in 1...300 {
            let b = Bench()
            b.folder.remove("trash"); b.trash = StandInTrash(b.p(".Trash"))
            b.folder.file("in/dir/a", "a"); b.folder.file("in/dir/b", "b"); b.folder.file("out/dir/c", "c")
            b.folder.lock("in/dir/b"); b.folder.protect("in/dir", also: TestFolder.friend); b.folder.mode("in/dir", 0o555); b.folder.lock("in/dir")
            func state() -> [String] { ["in/dir", "in/dir/a", "in/dir/b"].map { b.folder.hold($0) } }
            let start = state()
            if what != "move" { #expect(b.worker.perform(.move([b.p("in/dir")], to: b.p("out")), ask: { _ in (.merge, false) }, loosen: { _ in true }).problems == []) }
            if what == "redo" { #expect(b.worker.undo()?.problems == []) }
            let ended = CrashTests.run([b.path, b.p("notes"), b.p(".Trash"), "\(step)", what, "loosen", b.p("out"), b.p("in/dir")])
            let again = Bench.worker(b.p("notes"), b.trash, b.path)
            _ = again.recover()
            #expect(again.recover().isEmpty && b.leftovers.isEmpty, "\(what), step \(step)")
            #expect(!b.folder.hold(".Trash/dir").contains("locked"), "\(what), step \(step)")
            for _ in 0..<4 { guard let o = again.undo() else { break }; #expect(o.problems == [], "\(what), step \(step): \(o)") }
            #expect(state() == start && b.folder.text("in/dir/a") == "a" && b.folder.text("in/dir/b") == "b" && b.tree("out/dir").count == 2, "\(what), step \(step): \(state())")
            if let ended { #expect(ended == 0 && step > 10, "\(what) needs \(step) steps"); return }
        }
        Issue.record("it never came to an end")
    }
    @Test(arguments: ["putBack", "undo", "redo"]) func replacingEndedInTheMiddle(what: String) {
        for step in 1...300 {
            let b = Bench()
            b.folder.remove("trash"); b.trash = StandInTrash(b.p(".Trash")); b.worker.home = b.path
            b.folder.file("in/a", "old"); b.folder.lock("in/a")
            #expect(b.worker.perform(.trash([b.p("in/a")]), loosen: { _ in true }).problems == [])
            b.folder.file("in/a", "new")
            if what != "putBack" { #expect(b.worker.perform(.putBack([PutBack(b.p(".Trash/a"), to: b.p("in/a"), makesFolder: false)]), ask: { _ in (.replace, false) }).problems == []) }
            if what == "redo" { #expect(b.worker.undo()?.problems == []) }
            let ended = CrashTests.run([b.path, b.p("notes"), b.p(".Trash"), "\(step)", what, "loosen", b.p("in")] + (what == "putBack" ? [b.p(".Trash/a")] : []) + [b.p("in/a")])
            let again = Bench.worker(b.p("notes"), b.trash, b.path)
            again.home = b.path
            _ = again.recover()
            #expect(again.recover().isEmpty && b.leftovers.isEmpty, "\(what), step \(step)")
            func texts() -> [String] { b.tree(".Trash").keys.filter { !$0.isEmpty }.compactMap { b.folder.text(".Trash" + $0) } }
            #expect((texts() + [b.folder.text("in/a") ?? "nothing"]).sorted() == ["new", "old"], "\(what), step \(step): both are there")
            // Back to where the old one lies in the Trash.
            if b.folder.text("in/a") == "old" { let o = again.undo(); #expect(o?.problems == [], "\(what), step \(step): \(String(describing: o))") }
            #expect(b.folder.text("in/a") == "new" && b.folder.hold("in/a") == "644" && texts() == ["old"], "\(what), step \(step)")
            let place = again.trashContents([b.p(".Trash")]).paths[0]
            #expect(again.origins([place]) == [place: b.p("in/a")], "\(what), step \(step): \(again.origins([place]))")
            #expect(again.perform(.putBack([PutBack(place, to: b.p("in/a"), makesFolder: false)]), ask: { _ in (.replace, false) }).problems == [] && b.folder.text("in/a") == "old" && b.folder.hold("in/a") == "locked 644", "\(what), step \(step): \(b.folder.hold("in/a"))")
            if let ended { #expect(ended == 0 && step > 5, "\(what) needs \(step) steps"); return }
        }
        Issue.record("it never came to an end")
    }
    @Test func aLockedFolderIsNotCalledReadOnly() {
        b.folder.file("in/dir/a", "a"); b.folder.lock("in/dir")
        #expect(b.worker.held([b.p("in/dir/a")]) == Held(locked: [b.p("in/dir")]))
    }
    @Test func aWayThroughALinkIsTheSameItem() {
        b.folder.file("in/dir/x", "x"); b.folder.lock("in/dir/x"); b.folder.link("way", to: b.p("in"))
        let paths = [b.p("way/dir")]
        #expect(b.worker.held(paths, inside: true) == Held(inside: [b.p("in/dir")]))
        var asked: [Held] = []
        #expect(b.worker.perform(.deleteForGood(paths), loosen: { asked.append($0); return true }).problems == [] && asked == [Held(inside: [b.p("in/dir")])])
    }
    /// Notes are kept for the last 100 changes, and longer if something in the Trash needs them.
    @Test func whatHeldItIsKnownAfterManyOtherChanges() {
        b.folder.file("in/plan.txt", "p"); b.folder.lock("in/plan.txt"); b.folder.file("in/Music/song", "s"); b.folder.protect("in/Music")
        b.folder.file("in/gone", "g"); b.folder.lock("in/gone")
        let start = [b.folder.hold("in/plan.txt"), b.folder.hold("in/Music")]
        #expect(b.worker.perform(.trash([b.p("in/plan.txt"), b.p("in/Music")]), loosen: { _ in true }).problems == [])
        #expect(b.worker.perform(.trash([b.p("in/gone")]), loosen: { _ in true }).problems == [])
        b.folder.remove(".Trash/gone")
        for i in 0..<Journal.kept + 5 { _ = b.worker.perform(.newFile(in: b.p("in"), name: "n\(i)")) }
        #expect(b.worker.journal.numbers.count == Journal.kept + 1, "one is needed, and the other is not")
        #expect(back("plan.txt", "Music").problems == [] && [b.folder.hold("in/plan.txt"), b.folder.hold("in/Music")] == start)
    }
    /// The disk takes the copy, but not its lock. The item was moved all the same.
    @Test func aDiskThatTakesNoLock() {
        final class State: @unchecked Sendable { var isGone = false }
        let state = State(), goal = b.p("out/plan.txt"), root = b.path, b = b
        b.folder.folder("out"); b.folder.file("in/plan.txt", "p"); b.folder.lock("in/plan.txt")
        let w = Worker(journal: b.p("notes"), trash: b.trash, name: "test") { $0.hasPrefix(root + "/") && !(state.isGone && $0 == goal) }
        w.hand.beforeChange = { if $0 == "remove" { state.isGone = true } }
        w.isLoosening = true
        let o = w.run(ChangeNote(role: .change, of: nil, title: "Move", isLoosening: true), { true }, { _ in }) { outcome in
            try w.each([b.p("in/plan.txt")], &outcome) { try w.carry(.cross, $0, to: goal, replacing: nil) }
        }
        #expect(o.problems == [] && o.count == 1 && b.folder.text("out/plan.txt") == "p" && b.folder.hold("in/plan.txt") == "not there", "\(o)")
        #expect(Bench.worker(b.p("notes"), b.trash, b.path).journal.unended.isEmpty)
    }
    @Test func aFolderInsideThatForbidsTakingThingsOut() {
        b.folder.file("in/dir/one/a", "a"); b.folder.file("in/dir/b", "b")
        b.folder.forbidTaking("in/dir/one")
        #expect(b.worker.perform(.deleteForGood([b.p("in/dir")])).problems.map(\.trouble) == [.protected] && b.folder.text("in/dir/b") == "b", "without a yes nothing goes")
        var asked: [Held] = []
        let o = b.worker.perform(.deleteForGood([b.p("in/dir")]), loosen: { asked.append($0); return true })
        #expect(o.problems == [] && asked == [Held(inside: [b.p("in/dir")])] && b.tree("in").count == 1, "\(o) \(asked)")
    }
    @Test func namesThatDifferOnlyInTheirCase() {
        b.folder.file("in/a", "1"); b.folder.file("in/e", "2")
        #expect(b.worker.perform(.renameMany([Renaming(b.p("in/a"), to: "y"), Renaming(b.p("in/e"), to: "A")])).problems == [])
        for _ in 0..<2 {
            #expect(b.worker.undo()?.problems == [] && b.folder.text("in/a") == "1" && b.folder.text("in/e") == "2")
            #expect(b.worker.redo()?.problems == [] && b.folder.text("in/y") == "1" && b.folder.text("in/A") == "2")
        }
    }
}

/// Random trees, held in random ways, and random changes: undone, done again and undone once more, everything is as it was after each step.
@Suite struct HeldRandomTests {
    private struct Dice: RandomNumberGenerator {
        var s: UInt64
        mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) }
    }
    private static let tops = ["in", "out"]
    private static func state(_ b: Bench) -> [String: String] {
        var all: [String: String] = [:]
        for top in tops { for (path, what) in b.tree(top) { all[top + path] = what.prefix { $0 != " " } + "|" + (b.folder.text(top + path) ?? "") + "|" + b.folder.hold(top + path) } }
        return all
    }
    /// HELD_FROM and HELD_COUNT choose others.
    @Test func thereAndBack() {
        func number(_ name: String) -> Int? { ProcessInfo.processInfo.environment[name].flatMap(Int.init) }
        let from = number("HELD_FROM") ?? 1
        for seed in from..<from + (number("HELD_COUNT") ?? 150) { if let wrong = Self.go(UInt64(seed)) { Issue.record("\(seed): \(wrong)") } }
    }
    private static func go(_ seed: UInt64) -> String? {
        var d = Dice(s: seed), files: [String] = []
        let b = Bench()
        b.folder.remove("trash"); b.trash = StandInTrash(b.p(".Trash"))
        func grow(_ at: String, _ depth: Int) {
            b.folder.folder(at); files.append(at)
            for n in ["a", "b", "c", "D"] where Int.random(in: 0..<10, using: &d) < 6 {
                let p = at + "/" + n
                if depth < 2, Bool.random(using: &d) { grow(p, depth + 1) } else { b.folder.file(p, "\(seed) " + p); files.append(p) }
            }
        }
        tops.forEach { grow($0, 0) }
        // The deepest first.
        for p in files.reversed() where !tops.contains(p) {
            switch Int.random(in: 0..<10, using: &d) {
            case 0: b.folder.lock(p)
            case 1: b.folder.protect(p)
            case 2: b.folder.mode(p, 0o555)
            case 3: b.folder.protect(p, also: TestFolder.friend); b.folder.mode(p, 0o555); b.folder.lock(p)
            default: break
            }
        }
        var log: [String] = [], states = [state(b)]
        func told(_ what: String, _ a: [String: String], _ c: [String: String]) -> String {
            what + "\n" + Set(a.keys).union(c.keys).sorted().filter { a[$0] != c[$0] }.map { "   \($0): \(a[$0] ?? "-") => \(c[$0] ?? "-")" }.joined(separator: "\n") + "\n" + log.joined(separator: "\n")
        }
        for _ in 0..<Int.random(in: 1...4, using: &d) {
            let now = state(b), paths = Array(now.keys.filter { !tops.contains($0) }.sorted().shuffled(using: &d).prefix(Int.random(in: 1...3, using: &d))).map(b.p)
            let folder = b.p(now.filter { $0.value.hasPrefix("folder") }.keys.sorted().randomElement(using: &d)!)
            guard !paths.isEmpty else { break }
            let change: Change
            var answers: [Conflict.Answer] = [.replace, .merge, .merge, .merge, .keepBoth, .skip]
            switch Int.random(in: 0..<6, using: &d) {
            case 0: change = .trash(paths)
            case 1: change = .move(paths, to: folder)
            case 2: change = .rename(paths[0], to: ["a", "x", "B", "d", "D"].randomElement(using: &d)!)
            case 3: let names = ["x", "y", "a", "A", "b", "c"].shuffled(using: &d); change = .renameMany(paths.enumerated().map { Renaming($1, to: names[$0]) })
            case 4: change = .gather(paths, in: folder, name: "new")
            default:
                let all = b.worker.trashContents([b.p(".Trash")]).paths, origins = b.worker.origins(all), makesFolder = Bool.random(using: &d)
                guard !all.isEmpty else { continue }
                change = .putBack(all.compactMap { p in origins[p].map { PutBack(p, to: $0, makesFolder: makesFolder) } })
                answers = [.replace, .keepBoth, .skip]
            }
            let answer = answers.randomElement(using: &d)!, last = b.worker.journal.undo.last
            let o = b.worker.perform(change, ask: { c in (answer == .replace && !c.canReplace || answer == .merge && !c.canMerge ? .keepBoth : answer, false) }, loosen: { _ in true })
            log.append("\(change) \(answer): \(o.count) \(o.problems)".replacingOccurrences(of: b.path + "/", with: ""))
            for path in b.worker.trashContents([b.p(".Trash")]).paths { let hold = b.folder.hold(".Trash/" + (path as NSString).lastPathComponent); if hold.contains("locked") || hold.contains("deny:delete") { return told("held in the Trash: \(path) \(hold)", [:], [:]) } }
            if b.worker.journal.undo.last != last { states.append(state(b)) } else if state(b) != states.last! { return told("changed without a note", states.last!, state(b)) }
        }
        for _ in 0..<2 {
            for k in (0..<states.count - 1).reversed() {
                if let o = b.worker.undo(), o.problems == [] {} else { return told("undo to \(k) refused", states[k], state(b)) }
                if state(b) != states[k] { return told("undo to \(k)", states[k], state(b)) }
            }
            for k in states.indices.dropFirst() {
                if let o = b.worker.redo(), o.problems == [] {} else { return told("redo to \(k) refused", states[k], state(b)) }
                if state(b) != states[k] { return told("redo to \(k)", states[k], state(b)) }
            }
        }
        return b.leftovers.isEmpty ? nil : "leftovers \(b.leftovers)"
    }
}
