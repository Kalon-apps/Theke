import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// Another program saves, writes and makes files in the same folders at any moment. What it has written last must always be somewhere to be seen.
@Suite(.serialized) struct OtherProgramTests {
    private struct Dice {
        var state: UInt64
        mutating func roll(_ n: Int) -> Int { state = state &* 6364136223846793005 &+ 1442695040888963407; return Int((state >> 33) % UInt64(n)) }
    }
    private final class Other: @unchecked Sendable {
        let roots: [String]
        var dice: Dice, number = 0, last: [String: String] = [:], log: [String] = []
        init(_ seed: UInt64, _ roots: [String]) { (dice, self.roots) = (Dice(state: seed), roots) }

        func all(_ kind: String) -> [String] {
            roots.flatMap { root in Bench.tree(root).filter { $0.value.hasPrefix(kind) && !$0.key.contains("/.test-") }.keys.sorted().map { root + $0 } }
        }
        func write(_ path: String, _ flags: Int32) -> Bool {
            let old = try? String(contentsOfFile: path, encoding: .utf8), f = open(path, O_WRONLY | flags, 0o644)
            guard f >= 0 else { return false }
            number += 1
            let text = "T\(number)T"
            Darwin.write(f, text, text.utf8.count); close(f)
            if let old { last[old] = nil }
            last[text] = path
            log.append("\(text) into \(path)")
            return true
        }
        func act() {
            guard dice.roll(6) == 0 else { return }
            let files = all("file "), folders = all("folder")
            guard !folders.isEmpty else { return }
            switch dice.roll(3) {
            case 0 where !files.isEmpty:
                // Saves as most programs do: a new file that takes the name.
                let file = files[dice.roll(files.count)], new = file + ".new", old = try? String(contentsOfFile: file, encoding: .utf8)
                guard write(new, O_CREAT | O_EXCL) else { return }
                if rename(new, file) == 0, let old { last[old] = nil }
            case 1 where !files.isEmpty: _ = write(files[dice.roll(files.count)], O_TRUNC)
            default: _ = write(folders[dice.roll(folders.count)] + "/" + ["a", "b", "c", "d"][dice.roll(4)], O_CREAT | O_EXCL)
            }
        }
    }

    private func go(_ seed: UInt64, on disk: String? = nil, _ b: Bench) {
        let roots = [b.p("one"), (disk ?? b.path) + "/two"], other = Other(seed, roots)
        var dice = Dice(state: seed &+ 77)
        for root in roots { for folder in ["", "/x", "/y"] { mkdir(root + folder, 0o755); for name in ["a", "b"] { _ = other.write(root + folder + "/" + name, O_CREAT) } } }
        b.worker.hand.beforeChange = { _ in other.act() }
        for step in 1...25 {
            let folders = other.all("folder"), items = other.all("file ") + folders.filter { !roots.contains($0) }
            guard !items.isEmpty else { return }
            let some = (0...dice.roll(2)).map { _ in items[dice.roll(items.count)] }, goal = folders[dice.roll(folders.count)], before = other.log.count
            let ask: Worker.Ask = { conflict in
                other.act()
                let n = dice.roll(4)
                return (n == 0 && conflict.canMerge ? .merge : n == 1 ? .skip : n == 2 || !conflict.canReplace ? .keepBoth : .replace, false)
            }
            let what: String
            switch dice.roll(6) {
            case 0, 1: what = "copy \(some) to \(goal)"; _ = b.worker.perform(.copy(some, to: goal), ask: ask)
            case 2, 3: what = "move \(some) to \(goal)"; _ = b.worker.perform(.move(some, to: goal), ask: ask)
            case 4 where dice.roll(3) == 0: what = "trash \(some[0])"; _ = b.worker.perform(.trash([some[0]]))
            case 5 where dice.roll(2) == 0: what = "redo"; _ = b.worker.redo()
            default: what = "undo"; _ = b.worker.undo()
            }
            let known = other.last.keys, places = roots + [b.p("trash")] + (disk.map { [$0 + "/trash"] } ?? [])
            let seen = places.flatMap { Bench.tree($0).filter { !$0.key.contains("/.test-") }.values }.joined(separator: "\n")
            let lost = known.filter { !seen.contains($0) }
            if !lost.isEmpty || !b.leftovers.isEmpty {
                Issue.record("round \(seed), step \(step), \(what): lost \(lost), hidden \(b.leftovers), the other wrote \(other.log[before...])")
                return
            }
        }
    }

    @Test func onOneDisk() { for seed in SmallDisk.areWanted ? 1...120 : 101...120 { go(UInt64(seed), Bench()) } }
    @Test(.enabled(if: SmallDisk.areWanted)) func onTwoDisks() {
        for seed in 1...8 {
            let b = Bench(), disk = SmallDisk(b, "APFS")
            go(UInt64(seed), on: disk.path, b)
            disk.takeAway()
        }
    }
}
