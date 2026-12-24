import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// A folder tree as a simple table: path to text, or nil for a folder.
private struct Model: Equatable {
    var items: [String: String?] = [:]
    func below(_ path: String) -> [String] { items.keys.filter { $0 == path || $0.hasPrefix(path + "/") } }
    func has(_ path: String) -> Bool { items[path] != nil }
    func isFolder(_ path: String) -> Bool { path.isEmpty || (has(path) && items[path]! == nil) }
    mutating func remove(_ path: String) { for p in below(path) { items[p] = nil } }
    mutating func place(_ path: String, _ goal: String, isCopy: Bool) {
        let all = below(path).map { ($0, items[$0]!) }
        if !isCopy { remove(path) }
        for (p, text) in all { items.updateValue(text, forKey: goal + p.dropFirst(path.count)) }
    }
    mutating func bring(_ path: String, _ folder: String, isCopy: Bool, isMerging: Bool = false, _ answer: (Bool) -> Conflict.Answer) {
        let name = Worker.name(path), parent = String(path.dropLast(name.count + 1)), goal = folder + "/" + name
        if folder == path || folder.hasPrefix(path + "/") || (parent == folder && !isCopy) { return }
        func free(_ isSame: Bool) -> String {
            for n in 1... { let new = folder + "/" + Names.next(name, isFolder: isFolder(path), isCopy: isSame, n); if !has(new) { return new } }
            return ""
        }
        guard has(goal) else { return place(path, goal, isCopy: isCopy) }
        if parent == folder { return place(path, free(true), isCopy: true) }
        let isAbove = parent == goal || parent.hasPrefix(goal + "/")
        let canMerge = isFolder(path) && isFolder(goal) && !isAbove
        // Said for the folder above, it holds for all in it.
        switch isMerging && canMerge ? .merge : answer(canMerge) {
        case .keepBoth: place(path, free(false), isCopy: isCopy)
        case .replace where isAbove: break
        case .replace:
            // The old one goes when the new one is already out of it.
            var new = Model(); for p in below(path) { new.items.updateValue(items[p]!, forKey: p) }
            if !isCopy { remove(path) }
            remove(goal)
            for (p, text) in new.items { items.updateValue(text, forKey: goal + p.dropFirst(path.count)) }
        case .merge:
            let children = items.keys.filter { $0.hasPrefix(path + "/") && !$0.dropFirst(path.count + 1).contains("/") }.map { Worker.name($0).precomposedStringWithCanonicalMapping }.sorted().map { path + "/" + $0 }
            for child in children { bring(child, goal, isCopy: isCopy, isMerging: true, answer) }
            if !isCopy, below(path) == [path] { remove(path) }
        case .skip, .stop: break
        }
    }
}

@Suite struct RandomTests {
    /// Always the same numbers for the same start.
    struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
    private static func read(_ root: String) -> Model {
        var m = Model()
        for (path, what) in Bench.tree(root) where !path.isEmpty { m.items.updateValue(what == "folder" ? nil : what.split(separator: " ", maxSplits: 1).last.map { String($0.split(separator: " ")[0]) } ?? "", forKey: path) }
        return m
    }

    /// The names as they are written, since "ä" in one letter and in two are the same for Swift.
    static func spelled(_ root: String) -> Set<[UInt8]> { Set(Bench.tree(root).keys.map { Array($0.utf8) }) }

    /// 40 rounds of 75 changes: each one gives what the simple model says; then all are undone one by one, and all done again.
    @Test(arguments: 1...40) func anyChangesAllUndoneAllDoneAgain(round: Int) { RandomTests.go(UInt64(round), 75) { $0.p("root") } }

    static func go(_ seed: UInt64, _ changes: Int, prepare: (Bench) -> String) {
        let b = Bench(), root = prepare(b)
        try! FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        var dice = Dice(state: seed), text = 0
        let names = ["a", "b", "c.txt", "d.tar.gz", "ä ö", "x\ny"]
        for _ in 0..<25 {
            let folders = [""] + Bench.tree(root).filter { $0.value == "folder" }.keys.sorted()
            let path = root + folders.randomElement(using: &dice)! + "/" + names.randomElement(using: &dice)!
            guard access(path, F_OK) != 0 else { continue }
            if Bool.random(using: &dice) { mkdir(path, 0o755) } else { text += 1; try! Data("t\(text)".utf8).write(to: URL(fileURLWithPath: path)) }
        }
        var model = read(root), states = [model], spellings = [spelled(root)]
        for number in 1...changes {
            let all = model.items.keys.sorted(), folders = [""] + all.filter { model.isFolder($0) }
            let paths = Array(Set((0..<Int.random(in: 1...3, using: &dice)).compactMap { _ in all.randomElement(using: &dice) })).sorted()
            let folder = folders.randomElement(using: &dice)!, name = names.randomElement(using: &dice)!, before = model
            let answers = (0..<40).map { _ in [Conflict.Answer.replace, .skip, .keepBoth, .merge].randomElement(using: &dice)! }
            var a = 0, m = 0
            func answer(_ canMerge: Bool, _ n: inout Int) -> Conflict.Answer { n += 1; let x = answers[n % 40]; return x == .merge && !canMerge ? .replace : x }
            let change: Change
            switch Int.random(in: 0..<10, using: &dice) {
            case 0..<3 where !paths.isEmpty && all.count < 250:
                change = .copy(paths.map { root + $0 }, to: root + folder)
                for p in paths where model.has(p) && model.isFolder(folder) { model.bring(p, folder, isCopy: true) { answer($0, &m) } }
            case 3..<7 where !paths.isEmpty:
                change = .move(paths.map { root + $0 }, to: root + folder)
                for p in paths where model.has(p) && !paths.contains(where: { p.hasPrefix($0 + "/") }) { model.bring(p, folder, isCopy: false) { answer($0, &m) } }
            case 7 where paths.count > 0 && all.count > 8:
                change = .trash(paths.map { root + $0 })
                for p in paths { model.remove(p) }
            case 8 where !paths.isEmpty:
                change = .rename(root + paths[0], to: name)
                let goal = Worker.join(Worker.split(paths[0]).folder, name)
                if !model.has(goal) { model.place(paths[0], goal, isCopy: false) }
            default:
                change = .newFolder(in: root + folder, name: name)
                if !model.has(folder + "/" + name) { model.items.updateValue(nil, forKey: folder + "/" + name) }
            }
            let outcome = b.worker.perform(change, ask: { (answer($0.canMerge, &a), false) })
            let now = read(root)
            guard now == model else {
                let wrong = Set(now.items.keys).symmetricDifference(model.items.keys).sorted()
                Issue.record(Comment(rawValue: "round \(seed), change \(number), \(change) \(answers.prefix(5)): \(outcome.problems) \(wrong)".replacingOccurrences(of: root, with: "")))
                return
            }
            if b.worker.journal.undo.count > states.count - 1 { states.append(model); spellings.append(spelled(root)) } else if now != before { Issue.record("a change without a note"); return }
        }
        let last = states.count - 1
        guard last > 20 else { Issue.record("only \(last) changes"); return }
        for n in stride(from: last - 1, through: 0, by: -1) {
            let o = b.worker.undo()
            guard o?.problems == [], read(root) == states[n], spelled(root) == spellings[n] else {
                if ProcessInfo.processInfo.environment["SHOW"] != nil { let j = b.worker.journal; print("SHOW", (j.undo + j.redo).last ?? 0, j.items(o?.count == 0 ? j.undo.last! : j.redo.last!).map { "\($0)" }.joined(separator: "\nSHOW ").replacingOccurrences(of: root, with: "")) }
                Issue.record("round \(seed), undo \(n + 1): \(String(describing: o))"); return }
        }
        #expect(b.worker.undo() == nil)
        for n in 1...last {
            let o = b.worker.redo()
            guard o?.problems == [], read(root) == states[n] else { Issue.record("round \(seed), redo \(n): \(String(describing: o))"); return }
        }
        #expect(b.leftovers.isEmpty && Bench.tree(root).keys.allSatisfy { !$0.contains("/.test-") })
    }
}
