import Darwin
import Foundation

/// What is done at the start with changes that were interrupted by a crash or a power cut.
extension Worker {
    /// A change that was interrupted.
    public struct Interrupted: Equatable, Sendable {
        public var title: String
        /// Copies that were not whole. They are gone again, and what they were copied from is there.
        public var damaged: [String] = []
        /// They are in the Trash. If not, their disk has none.
        public var areInTrash = true
        /// What such a copy had replaced.
        public struct Replaced: Equatable, Sendable { public let name: String, isBack: Bool }
        public var replaced: [Replaced] = []
        /// Copies that may not be whole, but something in them is newer, so they stay for the user to look at.
        public var doubtful: [String] = []
        /// What was going away when it was interrupted, so that a part of it is gone.
        public struct Rest: Equatable, Sendable {
            public let path: String
            /// The whole one, if it is known where it is now.
            public var copy: String?
            public var isDeleted = false
        }
        public var rests: [Rest] = []
        /// It had been replaced already, and is here again under this name.
        public var beside: [String] = []
        /// They were changed since, so an undo that was not finished left them as they are.
        public var changed: [String] = []
        /// It can't be undone.
        public var isFinal = false
        /// Nothing was done, so there is nothing to undo.
        public var isNothing = false
        /// The original of a move, which waits here, out of sight, until the other disk is there again.
        public var waiting: String?
    }
    /// Sorts out what a crash has left. Called at the start, and when a disk is there again.
    /// Comparing the last copies with their originals can take long. Stopped, it is done the next time.
    public func recover(goOn: @escaping () -> Bool = { true }, tell: @escaping (Progress) -> Void = { _ in }) -> [Interrupted] {
        guard journal.exists else { return [] }
        return withRoom { self.recoverAll(goOn, tell) }
    }
    private func recoverAll(_ goOn: @escaping () -> Bool, _ tell: @escaping (Progress) -> Void) -> [Interrupted] {
        (try? withLock {
            journal.unended.compactMap { number in
                let date = journal.date(number)
                guard (try? journal.goOn(number)) != nil else { return nil }
                defer { journal.end() }
                guard let note = journal.note(number) else { journal.forget(number); return nil }
                var found = Interrupted(title: note.title)
                found.isFinal = note.isFinal == true
                course = Course()
                isLoosening = journal.isLoosening(number)
                (rests, beside, changed) = ([], [], [])
                do {
                    try sortOut(journal.lines(number))
                    try turnBack(number, unlessNewerThan: date)
                    (found.rests, found.beside, found.changed) = (rests, beside, changed)
                    course = Course(goOn: goOn) { c in
                        tell(Progress(title: "Checking recent copies", name: c.name, part: c.total > 0 ? min(1, Double(c.done) / Double(c.total)) : nil, done: c.done, total: c.total))
                    }
                    try takeAwayDamaged(number, &found)
                    guard case let (isClean, isClosed) = (cleanWorkFolders(), closeOpened()), isClean, isClosed else { return nil }
                    try journal.add(.end)
                } catch {
                    // The disk is away. The next start tries again.
                    _ = (cleanWorkFolders(), closeOpened())
                    found.waiting = waiting(number)
                    return found.waiting == nil ? nil : found
                }
                if journal.items(number).isEmpty { journal.forget(number); found.isNothing = true }
                return found
            }
        }) ?? []
    }
    /// The end was not noted, so the disks may not have got everything that was written.
    private func takeAwayDamaged(_ number: Int, _ found: inout Interrupted) throws {
        let all = journal.written(number)
        for (path, _, _, _) in all { let (parent, name) = Worker.split(path); if let folder = try? Folder(parent) { try? hand.walk(folder, name) { _, f in course.total += (f.kind == .file ? f.size : 0) + 1 } } }
        for (path, twin, mark, at) in all {
            guard course.goOn() else { throw Trouble.stopped }
            course.name = Worker.name(path)
            let (a, name) = Worker.split(path), (b, other) = Worker.split(twin)
            guard let copy = try? Folder(a), let original = try? Folder(b), mark.fits(original.facts(orNil: other)), let print = try? hand.fingerprint(copy, name), let state = try? hand.isCutShort(copy, name, original, other, at: at, course), state.isCut else { continue }
            guard course.goOn() else { throw Trouble.stopped }
            if state.isMore { found.doubtful.append(name); continue }
            let old = journal.replaced(path, number)
            do { try trash(path) } catch Trouble.noTrash {
                try delete(path, print: print)
                found.areInTrash = false
            }
            // What the copy had replaced comes back, if macOS lets us take it out of the Trash.
            if let old {
                let isBack = old.flatMap { try? move($0, to: path, replacing: nil) } != nil
                found.replaced.append(.init(name: name, isBack: isBack))
                try journal.add(isBack ? .void(path) : .voidOnly(path))
            } else { try journal.add(.void(path)) }
            found.damaged.append(name)
        }
    }
    private func waiting(_ number: Int) -> String? {
        for (plan, _) in Worker.open(journal.lines(number)).reversed() { if let there = try? Places(plan: plan, find: find).leaving(), there.folder.facts(orNil: there.name) != nil { return there.path } }
        return nil
    }

    /// The items that were begun and not brought to an end.
    static func open(_ lines: [Line]) -> [(plan: Plan, reached: Reached)] {
        var open: [(plan: Plan, reached: Reached)] = []
        for line in lines {
            switch line {
            case .begin(let plan): open.append((plan, Reached()))
            case .placing(let mark, let print): if !open.isEmpty { open[open.count - 1].reached.placing = (mark, print) }
            case .naming(let name): if !open.isEmpty { open[open.count - 1].reached.name = name }
            case .removing: if !open.isEmpty { open[open.count - 1].reached.isRemoving = true }
            case .done: _ = open.popLast()
            case .holding(let path, let from): if !open.isEmpty { open[open.count - 1].reached.holding = (path, from) }
            default: break
            }
        }
        return open
    }
    /// Noted in a group, but nothing by itself. Its own notes may be lost.
    private static func unheard(_ lines: [Line]) -> [Plan] {
        var all: [Plan] = [], begun: Set<String> = []
        for line in lines { switch line { case .coming(let plans, _): all += plans; case .begin(let plan): begun.insert(plan.target); default: break } }
        return all.filter { !begun.contains($0.target) }
    }
    private func sortOut(_ lines: [Line]) throws {
        for case .workFolder(let path, let disk, let number) in lines { workFolders[path] = Hidden(name: Worker.name(path), parent: Worker.split(path).folder, number: number, disk: disk) }
        opened = []
        for line in lines { switch line { case .opened(let one): opened.append(one); case .done(let steps): forget(steps); for case .renamed(let moves) in steps { follow(moves) }; default: break } }
        var late: Trouble?
        try takeBackRenaming(lines)
        for (plan, reached) in Worker.open(lines).reversed() {
            let steps = try settle(plan, reached, isAfterCrash: true, late: &late)
            try journal.add(.done(steps))
            forget(steps)
        }
        // Two can have wanted the same name; it belongs to one of them.
        var found: Set<String> = []
        for plan in Worker.unheard(lines) where !found.contains(plan.target) {
            let steps = try settle(plan, Reached(), isAfterCrash: true, late: &late)
            guard !steps.isEmpty else { continue }
            found.insert(plan.target)
            try journal.add(.begin(plan)); try journal.add(.done(steps))
        }
        guard cleanWorkFolders() else { throw Trouble.notThere }
    }
}
