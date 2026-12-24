import Darwin
import Foundation

/// What the window can ask for.
public enum Change: Equatable, Sendable {
    case copy([String], to: String)
    case move([String], to: String)
    case trash([String])
    /// Can't be undone. The window asks before.
    case deleteForGood([String])
    case rename(String, to: String)
    case newFolder(in: String, name: String)
    case newFile(in: String, name: String)
}

/// The name is taken at the goal.
public struct Conflict: Sendable {
    public enum Answer: Sendable { case replace, skip, keepBoth, merge, stop }
    public let source: String
    public let target: String
    public let sourceFacts: Facts
    public let targetFacts: Facts
    public let canReplace: Bool
    /// Both are folders.
    public let canMerge: Bool
}

public struct Progress: Equatable, Sendable {
    public var title: String
    public var name: String
    /// From 0 to 1, or nil if there is nothing to measure.
    public var part: Double?
    public var done: Int64
    public var total: Int64
}

public struct Outcome: Equatable, Sendable {
    public struct Problem: Equatable, Sendable {
        public let name: String
        public let trouble: Trouble
    }
    public var title = ""
    /// Where the items are now, for the selection.
    public var results: [String] = []
    public var problems: [Problem] = []
    public var skipped = 0
    public var isStopped = false
    /// Items that were done.
    public var count = 0
}

/// The only part of the program that changes files. It works on the thread it is called on, one change at a time, and knows no window.
/// Each item is done whole or not at all, also when the program ends in the middle: `recover` sorts that out at the next start.
public final class Worker: @unchecked Sendable {
    public typealias Ask = (Conflict) -> (Conflict.Answer, forAll: Bool)
    let journal: Journal
    private let trashCan: TrashCan
    let hand: Hand
    /// The start of the names of hidden working folders.
    private let mark: String
    private var course = Course()
    /// A hidden folder: its name, and the folder it is in, by path and number. That one is open unless the note of it was read after a crash.
    private struct Hidden { let name: String, parent: String, number: UInt64, disk: String; var folder: Folder? }
    private var workFolders: [String: Hidden] = [:]
    /// The open folders of the item at hand, by the paths in its plan. They stay the right ones when somebody renames them.
    private var held: [String: Folder] = [:]

    public init(journal: String, trash: TrashCan, name: String, mayTouch: @escaping @Sendable (String) -> Bool = { Worker.belongsToUser($0) }) {
        (self.journal, trashCan, mark) = (Journal(folder: journal), trash, "." + name + "-")
        hand = Hand(mayTouch: mayTouch)
    }

    /// Whole disks, Home itself and the folders of macOS are never touched, whatever is asked.
    public static func belongsToUser(_ path: String) -> Bool {
        if path == "/" || path == NSHomeDirectory() || path == NSHomeDirectory() + "/Library" { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if parts.count == 2, parts[0] == "Volumes" || parts[0] == "Users" { return false }
        if parts.count == 1 { return !["System", "Library", "Applications", "Users", "Volumes", "bin", "sbin", "usr", "etc", "var", "tmp", "private", "dev", "cores", "opt", "home"].contains(parts[0]) }
        return !["System", "bin", "sbin", "dev"].contains(parts[0]) && !(parts[0] == "usr" && parts[1] != "local")
    }

    // MARK: Asked by the window

    /// Folders can lie deeper in each other than the small stack of a queue allows.
    private func withRoom<T>(_ work: @escaping () -> T) -> T {
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: T?
        let thread = Thread { autoreleasepool { result = work() }; gate.signal() }
        thread.stackSize = 128 << 20
        thread.qualityOfService = .userInitiated
        thread.start()
        gate.wait()
        return result!
    }

    public func perform(_ change: Change, ask: @escaping Ask = { _ in (.stop, false) }, goOn: @escaping () -> Bool = { true }, tell: @escaping (Progress) -> Void = { _ in }) -> Outcome {
        withRoom { self.carryOut(change, ask, goOn, tell) }
    }
    private func carryOut(_ change: Change, _ ask: @escaping Ask, _ goOn: @escaping () -> Bool, _ tell: @escaping (Progress) -> Void) -> Outcome {
        run(ChangeNote(role: .change, of: nil, title: Worker.title(change), isFinal: Worker.isFinal(change)), goOn, tell) { outcome in
            var answers = Answers(ask)
            switch change {
            case .copy(let paths, let folder): try self.bring(paths, folder, isCopy: true, &answers, &outcome)
            case .move(let paths, let folder): try self.bring(Worker.roots(paths), folder, isCopy: false, &answers, &outcome)
            case .trash(let paths): try self.each(Worker.roots(paths), &outcome) { path in try self.trash(path); return nil }
            case .deleteForGood(let paths):
                let paths = Worker.roots(paths)
                for path in paths { let (parent, name) = Worker.split(path); if let folder = try? Folder(parent) { try? self.hand.walk(folder, name) { _, _ in self.course.total += 1 } } }
                try self.each(paths, &outcome) { path in try self.delete(path); return nil }
            case .rename(let path, let name): try self.each([path], &outcome) { path in
                if let trouble = Names.check(name, was: Worker.name(path)) { throw trouble }
                let target = (path as NSString).deletingLastPathComponent
                return try self.move(path, to: Worker.join(target, name), replacing: nil)
            }
            case .newFolder(let folder, let name), .newFile(let folder, let name): try self.each([Worker.join(folder, name)], &outcome) { path in
                if let trouble = Names.check(name) { throw trouble }
                let parent = try Folder(folder)
                if case .newFolder = change { try self.hand.makeFolder(name, in: parent) } else { try self.hand.makeFile(name, in: parent) }
                try self.journal.add(.done([.made(parent.path(name), print: try self.hand.fingerprint(parent, name), twin: nil)]))
                return path
            }
            }
        }
    }

    public var canUndo: Bool { (try? withLock { !journal.undo.isEmpty }) ?? false }
    public var canRedo: Bool { (try? withLock { !journal.redo.isEmpty }) ?? false }
    /// Nil if there is nothing to undo.
    public func undo(goOn: @escaping () -> Bool = { true }, tell: @escaping (Progress) -> Void = { _ in }) -> Outcome? { withRoom { self.turnAround(.undo, goOn, tell) } }
    public func redo(goOn: @escaping () -> Bool = { true }, tell: @escaping (Progress) -> Void = { _ in }) -> Outcome? { withRoom { self.turnAround(.redo, goOn, tell) } }

    /// A change that was interrupted.
    public struct Interrupted: Equatable, Sendable {
        public var title: String
        /// Copies that were not whole. They are gone again, and what they were copied from is there.
        public var damaged: [String] = []
        /// They are in the Trash. If not, their disk has none.
        public var areInTrash = true
        /// Nothing was done, so there is nothing to undo.
        public var isNothing = false
        /// The original of a move, which waits here, out of sight, until the other disk is there again.
        public var waiting: String?
    }
    /// Sorts out what a crash has left. Called once at the start.
    public func recover() -> [Interrupted] {
        guard journal.exists else { return [] }
        return withRoom { self.recoverAll() }
    }
    private func recoverAll() -> [Interrupted] {
        (try? withLock {
            journal.unended.compactMap { number in
                guard (try? journal.goOn(number)) != nil else { return nil }
                defer { journal.end() }
                guard let title = journal.note(number)?.title else { journal.forget(number); return nil }
                var found = Interrupted(title: title)
                do {
                    try sortOut(journal.lines(number))
                    try turnBack(number)
                    try takeAwayDamaged(number, &found)
                    guard cleanWorkFolders() else { return nil }
                    try journal.add(.end)
                } catch {
                    // The disk is away. The next start tries again.
                    _ = cleanWorkFolders()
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
        for (path, twin, mark, at) in journal.written(number) {
            let (a, name) = Worker.split(path), (b, other) = Worker.split(twin)
            guard let copy = try? Folder(a), let original = try? Folder(b), mark.fits(original.facts(orNil: other)), let print = try? hand.fingerprint(copy, name), let state = try? hand.isCutShort(copy, name, original, other, at: at), state.isCut else { continue }
            do { try trash(path) } catch Trouble.noTrash {
                guard !state.isMore else { continue }
                try delete(path, print: print)
                found.areInTrash = false
            }
            try journal.add(.void(path))
            found.damaged.append(name)
        }
    }
    private func waiting(_ number: Int) -> String? {
        for (plan, _) in Worker.open(journal.lines(number)).reversed() { if let there = try? Places(plan: plan, find: find).leaving(), there.folder.facts(orNil: there.name) != nil { return there.path } }
        return nil
    }

    // MARK: One change

    private func withLock<T>(_ work: () throws -> T) throws -> T {
        try journal.takeLock()
        defer { journal.unlock() }
        return try work()
    }

    private func run(_ note: ChangeNote, _ goOn: @escaping () -> Bool, _ tell: @escaping (Progress) -> Void, _ work: @escaping (inout Outcome) throws -> Void) -> Outcome {
        var outcome = Outcome()
        outcome.title = note.title
        course = Course(goOn: goOn) { c in
            tell(Progress(title: note.title, name: c.name, part: c.total > 0 ? min(1, Double(c.done) / Double(c.total)) : nil, done: c.done, total: c.total))
        }
        do {
            try withLock {
                let number = try journal.begin(note)
                defer { journal.end() }
                do { try work(&outcome) } catch Trouble.stopped { outcome.isStopped = true } catch let trouble as Trouble { outcome.problems.append(.init(name: "", trouble: trouble)) }
                guard cleanWorkFolders(), !journal.isOpen(number) else { return }
                if course.hasWritten { outcome.results.first.map { _ = sync_volume_np($0, SYNC_VOLUME_WAIT | SYNC_VOLUME_FULLSYNC) } }
                try journal.add(.end)
                // Where nothing was done, there is nothing to undo either.
                if journal.items(number).isEmpty { journal.forget(number) } else { journal.load(); journal.tidy() }
            }
        } catch let trouble as Trouble { outcome.problems.append(.init(name: "", trouble: trouble)) } catch { outcome.problems.append(.init(name: "", trouble: .other(EIO))) }
        return outcome
    }

    /// If a single one deep in a folder was the reason, that is named.
    private func problem(_ name: String, _ trouble: Trouble) -> Outcome.Problem {
        defer { hand.culprit = [] }
        let isAboutAll = [.partDeleted, .restStays, .originalStays, .partGone, .diskGone].contains(trouble)
        return .init(name: isAboutAll || hand.culprit.isEmpty ? name : hand.culprit.joined(separator: "/"), trouble: trouble)
    }

    /// One item that fails doesn't stop the others, unless all of them would fail.
    private func each(_ paths: [String], _ outcome: inout Outcome, _ work: (String) throws -> String?) throws {
        for path in paths {
            guard course.goOn() else { throw Trouble.stopped }
            hand.culprit = []
            do {
                if let result = try work(path) { outcome.results.append(result) }
                outcome.count += 1
            } catch Trouble.stopped { throw Trouble.stopped } catch let trouble as Trouble {
                outcome.problems.append(problem(Worker.name(path), trouble))
                if trouble == .full { return }
            }
        }
    }

    private static func isFinal(_ change: Change) -> Bool { if case .deleteForGood = change { return true }; return false }
    public static func title(_ change: Change) -> String {
        func what(_ paths: [String]) -> String { paths.count == 1 ? "“\(name(paths[0]))”" : "\(paths.count) items" }
        switch change {
        case .copy(let paths, let to): return "Copy \(what(paths)) to “\(name(to))”"
        case .move(let paths, let to): return "Move \(what(paths)) to “\(name(to))”"
        case .trash(let paths): return "Move \(what(paths)) to the Trash"
        case .deleteForGood(let paths): return "Delete \(what(paths)) for good"
        case .rename(let path, let new): return "Rename \(what([path])) to “\(new)”"
        case .newFolder(_, let name): return "New folder “\(name)”"
        case .newFile(_, let name): return "New file “\(name)”"
        }
    }
    /// The same once it is done: "Copy" becomes "Copied".
    public static func doneTitle(_ title: String) -> String {
        for (now, then) in [("Copy ", "Copied "), ("Move ", "Moved "), ("Delete ", "Deleted "), ("Rename ", "Renamed ")] where title.hasPrefix(now) { return then + title.dropFirst(now.count) }
        return title
    }
    /// Without what goes along anyway, because the folder it is in is there too.
    static func roots(_ paths: [String]) -> [String] {
        let all = Set(paths)
        return paths.filter { path in
            var up = (path as NSString).deletingLastPathComponent
            while up.count > 1 { if all.contains(up) { return false }; up = (up as NSString).deletingLastPathComponent }
            return true
        }
    }
    static func name(_ path: String) -> String { (path as NSString).lastPathComponent }
    static func join(_ folder: String, _ name: String) -> String { folder == "/" ? "/" + name : folder + "/" + name }
    static func split(_ path: String) -> (folder: String, name: String) { ((path as NSString).deletingLastPathComponent, name(path)) }

    // MARK: Copy and move with conflicts

    /// Remembers an answer that shall hold for all that follow of the same kind: files on files, folders on folders, one on the other.
    private struct Answers {
        let ask: Ask
        var kept: [[Bool]: Conflict.Answer] = [:]
        init(_ ask: @escaping Ask) { self.ask = ask }
        mutating func answer(_ conflict: Conflict) -> Conflict.Answer {
            let kinds = [conflict.sourceFacts, conflict.targetFacts].map { $0.kind == .folder }
            if let known = kept[kinds], known != .replace || conflict.canReplace { return known }
            let (answer, forAll) = ask(conflict)
            if forAll { kept[kinds] = answer }
            return answer
        }
    }

    private func bring(_ paths: [String], _ folder: String, isCopy: Bool, _ answers: inout Answers, _ outcome: inout Outcome) throws {
        let target = try Folder(folder)
        try measure(paths, target, isCopy: isCopy)
        for path in paths { try bring(path, target, isCopy: isCopy, &answers, &outcome) }
    }

    /// What there is to do, for the progress, and whether there is room for it.
    private func measure(_ paths: [String], _ target: Folder, isCopy: Bool) throws {
        guard let device = target.facts?.device else { return }
        var room: Int64 = 0
        let hasHoles = target.can(0, VOL_CAP_FMT_SPARSE_FILES)
        for path in paths {
            let (parent, name) = Worker.split(path)
            guard let folder = try? Folder(parent), let facts = try? folder.facts(name), isCopy || facts.device != device else { continue }
            try? hand.walk(folder, name) { _, facts in
                let size = (facts.kind == .file ? facts.size : 0) + 1
                if facts.device != device { room += facts.kind == .file && hasHoles ? facts.room + 1 : size }
                course.total += facts.device != device && !isCopy ? size * 2 : size
                guard course.goOn() else { throw Trouble.stopped }
            }
        }
        var s = statfs()
        if room > 0, fstatfs(target.descriptor, &s) == 0, Int64(s.f_bavail) * Int64(s.f_bsize) < room { throw Trouble.full }
    }

    /// `isMerging`: it was said for the folder it is in that the two become one, so that holds for the folders in it too.
    private func bring(_ path: String, _ target: Folder, isCopy: Bool, isMerging: Bool = false, _ answers: inout Answers, _ outcome: inout Outcome) throws {
        guard course.goOn() else { throw Trouble.stopped }
        hand.culprit = []
        var name = Worker.name(path), parent: Folder?
        do {
            let source = try Folder(Worker.split(path).folder)
            parent = source
            name = source.stored(name)
            guard let facts = try source.facts(name) else { throw Trouble.notThere }
            if facts.kind == .folder, try Worker.isInside(target, facts) { throw Trouble.intoItself }
            let isSamePlace = target.facts?.isSameItem(as: source.facts ?? facts) == true
            if isSamePlace, !isCopy { outcome.skipped += 1; return }
            var goal = name, old: Facts?
            if let taken = try target.facts(name) {
                if isSamePlace { goal = try Names.free(name, in: target, isFolder: facts.kind == .folder, isCopy: true) } else {
                    // A folder can't make room for something that is inside of it.
                    let isAbove = taken.kind == .folder ? try Worker.isInside(source, taken) : false
                    let conflict = Conflict(source: path, target: target.path(name), sourceFacts: facts, targetFacts: taken,
                                            canReplace: !isAbove && Worker.canSwap(target), canMerge: facts.kind == .folder && taken.kind == .folder && !isAbove)
                    switch isMerging && conflict.canMerge ? .merge : answers.answer(conflict) {
                    case .stop: throw Trouble.stopped
                    case .skip: outcome.skipped += 1; return
                    case .keepBoth: goal = try Names.free(name, in: target, isFolder: facts.kind == .folder, isCopy: false)
                    case .replace:
                        guard conflict.canReplace else { throw Trouble.cannotReplace }
                        old = taken
                        // As the old one is spelled (ä in one letter or two, upper or lower case), so that undo gives that back.
                        goal = target.stored(name)
                    case .merge:
                        guard conflict.canMerge else { throw Trouble.taken }
                        return try merge(source, name, into: Folder(name, in: target), isCopy: isCopy, &answers, &outcome)
                    }
                }
            }
            let new = target.path(goal), from = source.path(name)
            outcome.results.append(try isCopy ? carry(.copy, from, to: new, replacing: old) : move(from, to: new, replacing: old))
            outcome.count += 1
        } catch Trouble.stopped { throw Trouble.stopped } catch let trouble as Trouble {
            // A folder gives no facts any more when its disk was pulled out.
            let isGone = target.facts == nil || parent.map { $0.facts == nil } == true
            outcome.problems.append(problem(name, isGone ? .diskGone : trouble))
            if trouble == .full || isGone { throw Trouble.stopped }
        }
    }

    /// The items of one folder go into another, one by one. What was not taken stays where it was.
    private func merge(_ parent: Folder, _ name: String, into target: Folder, isCopy: Bool, _ answers: inout Answers, _ outcome: inout Outcome) throws {
        let source = try Folder(name, in: parent), before = outcome.count
        for child in try source.items().sorted(by: { $0.precomposedStringWithCanonicalMapping < $1.precomposedStringWithCanonicalMapping }) where child != ".DS_Store" { try bring(source.path(child), target, isCopy: isCopy, isMerging: true, &answers, &outcome) }
        // An emptied folder goes to the Trash and is not removed, so that it comes back as it was.
        cleanWorkFolder(in: source)
        cleanWorkFolder(in: target)
        if !isCopy, try source.names().allSatisfy({ $0 == ".DS_Store" }) {
            try trash(source.path)
            if outcome.count == before { outcome.count += 1 }
        }
        outcome.results.append(target.path)
    }

    /// Whether a folder is that item or lies in it.
    static func isInside(_ folder: Folder, _ item: Facts) throws -> Bool {
        var here = folder
        for _ in 0..<2000 {
            guard let facts = here.facts else { throw Trouble.notThere }
            if facts.isSameItem(as: item) { return true }
            let up = try Folder(up: here)
            if up.facts?.isSameItem(as: facts) == true { return false }
            here = up
        }
        return true
    }
    /// Whether the disk can exchange two items in one step.
    static func canSwap(_ folder: Folder) -> Bool { folder.can(1, VOL_CAP_INT_RENAME_SWAP) }

    // MARK: One item

    /// Does one item. If it fails on the way, the same code that helps after a crash finishes it or takes it back.
    @discardableResult private func item(_ plan: Plan, _ source: Folder, _ target: Folder? = nil, _ work: (inout Reached) throws -> Void) throws -> [Step] {
        var reached = Reached()
        held[Worker.split(plan.source).folder] = source
        if let target { held[Worker.split(plan.target).folder] = target }
        hand.onHolding = { [journal] in try journal.add(.holding($0, from: $1)) }
        defer { held = [:]; hand.onHolding = nil }
        try journal.add(.begin(plan))
        var trouble: Trouble?
        do { try work(&reached) } catch let t as Trouble { trouble = t }
        let steps: [Step], culprit = hand.culprit
        defer { if !culprit.isEmpty { hand.culprit = culprit } }
        do { steps = try settle(plan, reached, isAfterCrash: false, late: &trouble) } catch { throw trouble ?? (error as? Trouble) ?? .other(EIO) }
        try journal.add(.done(steps))
        if let trouble { throw trouble }
        // Nothing is called done that can't be seen.
        guard !steps.isEmpty else { throw Trouble.changedMeanwhile }
        if plan.kind == .cross, !steps.contains(where: { if case .removed = $0 { return true }; return false }) { throw Trouble.originalStays }
        return steps
    }
    /// How far one item had come.
    private struct Reached {
        var placing: (mark: Mark, print: UInt64)?
        var isRemoving = false
        var holding: (path: String, from: String)?
    }

    /// Returns the path where it is now.
    private func move(_ from: String, to goal: String, replacing old: Facts?) throws -> String {
        let (parent, given) = Worker.split(from), (targetParent, new) = Worker.split(goal)
        let source = try Folder(parent), target = try Folder(targetParent), name = source.stored(given)
        guard let facts = try source.facts(name) else { throw Trouble.notThere }
        guard facts.device == target.facts?.device else { return try carry(.cross, from, to: goal, replacing: old) }
        var plan = Plan(kind: .move, source: source.path(name), target: target.path(new), mark: Mark(facts), old: old.map(Mark.init), sourceDisk: source.volume, targetDisk: target.volume, sourceFolder: source.number, targetFolder: target.number)
        guard old != nil else {
            if name.utf8.elementsEqual(new.utf8), source.facts?.isSameItem(as: target.facts!) == true { return goal }
            try item(plan, source, target) { reached in
                try hand.relocate(source, name, to: target, new)
                if let now = try target.facts(new) { reached.placing = (Mark(now), 0) }
            }
            return target.path(new)
        }
        let work = try workFolder(in: target)
        plan.work = work.path(new)
        try item(plan, source, target) { reached in
            try hand.relocate(source, name, to: work, new)
            // It may have been saved anew at the last moment.
            let mark = try work.facts(new).map(Mark.init) ?? plan.mark
            try journal.add(.placing(mark, print: 0))
            reached.placing = (mark, 0)
            guard try plan.old!.fits(target.facts(new)) else { throw Trouble.changedMeanwhile }
            try hand.swap(work, new, with: target, new)
        }
        return target.path(new)
    }

    /// Copy, and for another disk compare and remove the original.
    /// `isLast`: what it is copied from goes afterwards, so the copy is compared and written out here too.
    private func carry(_ kind: Plan.Kind, _ from: String, to goal: String, replacing old: Facts?, isLast: Bool = false) throws -> String {
        let (parent, given) = Worker.split(from), (targetParent, new) = Worker.split(goal)
        let source = try Folder(parent), target = try Folder(targetParent), name = source.stored(given)
        guard let facts = try source.facts(name) else { throw Trouble.notThere }
        let isMove = kind == .cross, isCareful = isMove || isLast
        var before: UInt64 = 0, leaving: Folder?
        if isMove {
            // Everything that could keep the original from being taken away is looked at before the long copying.
            try hand.walk(source, name) { _, f in if f.isLocked { throw Trouble.locked } }
            leaving = try workFolder(in: source)
        }
        if isCareful { before = try hand.fingerprint(source, name) }
        let work = try workFolder(in: target)
        let plan = Plan(kind: kind, source: source.path(name), target: target.path(new), work: work.path(new), leaving: leaving?.path(name), mark: Mark(facts), old: old.map(Mark.init), sourceDisk: source.volume, targetDisk: target.volume, sourceFolder: source.number, targetFolder: target.number)
        course.isCareful = isCareful
        clean(in: source.path(name))
        try item(plan, source, target) { reached in
            try hand.copy(source, name, to: work, new, course)
            // A locked item can't be put into its place, so its copy isn't locked.
            if let copied = try work.facts(new), copied.isLocked { try hand.setFlags(new, in: work, copied.flags & ~Facts.locks) }
            if isCareful {
                try hand.compare(source, name, work, new, course)
                guard try hand.fingerprint(source, name) == before else { throw Trouble.changedMeanwhile }
            }
            if course.hasWritten { try journal.add(.written(at: Int64(clock_gettime_nsec_np(CLOCK_REALTIME)))) }
            let ready = (mark: Mark(try work.facts(new)!), print: try hand.fingerprint(work, new))
            try journal.add(.placing(ready.mark, print: ready.print))
            reached.placing = ready
            if let old = plan.old {
                guard try old.fits(target.facts(new)) else { throw Trouble.changedMeanwhile }
                try hand.swap(work, new, with: target, new)
            } else { try hand.relocate(work, new, to: target, new) }
            guard isMove, let leaving else { if isCareful { try hand.writeOut(target) }; return }
            try hand.relocate(source, name, to: leaving, name)
            // Also when the power fails now, the copy is on its disk. That can take a while, so only then a last look at the original.
            try hand.writeOut(target)
            guard try hand.fingerprint(leaving, name) == before else { throw Trouble.originalStays }
            try journal.add(.removing)
            reached.isRemoving = true
        }
        return target.path(new)
    }

    private func trash(_ path: String) throws {
        let (parent, given) = Worker.split(path)
        let source = try Folder(parent), name = source.stored(given)
        guard let facts = try source.facts(name) else { throw Trouble.notThere }
        if facts.isLocked { throw Trouble.locked }
        clean(in: source.path(name))
        try hand.check(source, name, "trash")
        let mark = Mark(facts), full = source.path(name)
        try journal.add(.begin(Plan(kind: .trash, source: full, mark: mark, sourceDisk: source.volume, sourceFolder: source.number)))
        do {
            let place = try putInTrash(source, name), (there, new) = Worker.split(place)
            // What was saved at the last moment is in the Trash now.
            let now = (try? Folder(there))?.facts(orNil: new).map(Mark.init) ?? mark
            try journal.add(.done([.trashed(full, to: place, now)]))
        } catch let trouble as Trouble {
            if try source.facts(name) != nil { try journal.add(.done([])) } else { try journal.add(.done([.trashed(full, to: nil, mark)])) }
            throw trouble
        }
    }

    private func putInTrash(_ folder: Folder, _ name: String) throws -> String {
        hand.beforeChange?("trash")
        // The Trash wants a path. If a folder on the way was renamed at this very moment, the next one is right.
        do { return try trashCan.put(folder.path(name)) } catch Trouble.notThere where folder.facts(orNil: name) != nil { return try trashCan.put(folder.path(name)) } catch Trouble.noPermission {
            // A folder that can only be read, as in `Hand.loosening`.
            guard let facts = try folder.facts(name), facts.kind == .folder, facts.mode & 0o200 == 0, (try? hand.setMode(name, in: folder, facts.mode | 0o700)) != nil else { throw Trouble.noPermission }
            do {
                let place = try trashCan.put(folder.path(name))
                let (there, new) = Worker.split(place)
                if let there = try? Folder(there) { try? hand.setMode(new, in: there, facts.mode) }
                return place
            } catch { try? hand.setMode(name, in: folder, facts.mode); throw error }
        } catch let trouble as Trouble { throw trouble } catch { throw Trouble.noTrash }
    }

    /// `twin`: another item that was compared and is the same. `print`: what it was like then; if it is newer by now it stays.
    private func delete(_ path: String, twin: String? = nil, print: UInt64? = nil) throws {
        let (parent, given) = Worker.split(path)
        let source = try Folder(parent), name = source.stored(given)
        guard let facts = try source.facts(name) else { throw Trouble.notThere }
        try hand.walk(source, name) { _, f in if f.isLocked { throw Trouble.locked } }
        course.name = name
        clean(in: source.path(name))
        let work = try workFolder(in: source)
        // Out of sight in one step, so that nobody meets half a folder.
        try item(Plan(kind: .remove, source: source.path(name), target: twin ?? "", leaving: work.path(name), mark: Mark(facts), sourceDisk: source.volume, sourceFolder: source.number), source) { reached in
            try hand.relocate(source, name, to: work, name)
            guard try Mark(facts).fits(work.facts(name)) else { throw Trouble.changedMeanwhile }
            if let print, try hand.fingerprint(work, name) != print { throw Trouble.changedSince }
            try journal.add(.removing)
            reached.isRemoving = true
        }
    }

    // MARK: Finishing or taking back

    /// One name in an open folder.
    private struct Spot {
        let folder: Folder, name: String
        func facts() throws -> Facts? { try folder.facts(name) }
        var path: String { folder.path(name) }
    }
    /// The four places of a plan, as far as they are there. Each is opened only when it is needed, since one of the two disks may be away.
    private struct Places {
        let plan: Plan
        let find: (String, UInt64, String) throws -> Folder?
        private func open(_ path: String, _ number: UInt64, _ disk: String) throws -> Spot? { try find(Worker.split(path).folder, number, disk).map { Spot(folder: $0, name: Worker.name(path)) } }
        /// In the hidden folder beside it.
        private func within(_ parent: Spot?, _ path: String) throws -> Spot? {
            guard let parent else { return nil }
            let (folder, name) = Worker.split(path)
            do { return Spot(folder: try Folder(Worker.name(folder), in: parent.folder), name: name) } catch Trouble.notThere { return nil }
        }
        func source() throws -> Spot? { try open(plan.source, plan.sourceFolder, plan.sourceDisk) }
        func target() throws -> Spot? { plan.target.isEmpty || plan.kind == .remove ? nil : try open(plan.target, plan.targetFolder, plan.targetDisk) }
        func work() throws -> Spot? { try plan.work.flatMap { try within(target(), $0) } }
        func leaving() throws -> Spot? { try plan.leaving.flatMap { try within(source(), $0) } }
        /// The paths as they are now, for the notes.
        func sourcePath() throws -> String { try source()?.path ?? plan.source }
        func targetPath() throws -> String { try target()?.path ?? plan.target }
    }

    /// Looks at the disk, brings one item into a whole state and tells what has been done in the end.
    /// Once an item is in its place it is finished; before that it is taken back.
    /// `late` tells what went wrong although the item is in order.
    private func settle(_ plan: Plan, _ reached: Reached, isAfterCrash: Bool, late: inout Trouble?) throws -> [Step] {
        let places = Places(plan: plan, find: find)
        if let holding = reached.holding { try letGo(holding, places) }
        switch plan.kind {
        case .trash:
            if plan.mark.fits(try places.source()?.facts()) { return [] }
            return [.trashed(plan.source, to: isAfterCrash ? locate(plan.mark, near: try places.source()) : nil, plan.mark)]
        case .remove: return try settleRemoval(places, reached, isAfterCrash, &late)
        case .move where plan.old == nil: return try settleRenaming(places, reached)
        case .move, .copy, .cross:
            do { _ = try places.target() } catch {
                // The other disk was pulled out. What is on it is looked at when it is there again, but the original must not wait for that,
                // unless a part of it may be gone already.
                if plan.kind == .cross, !(reached.isRemoving && isAfterCrash) { try comeBack(places) }
                throw error
            }
            guard let placing = reached.placing, try isPlaced(placing, places) else { try takeBack(places, reached.placing); return [] }
            var steps: [Step] = []
            if plan.old != nil {
                do { steps = try putAwayOld(places, placing, reached) } catch let trouble as Trouble {
                    // No Trash for the old one: everything back as it was.
                    guard try exchangeBack(places, placing) else { throw trouble }
                    if !isAfterCrash { late = trouble }
                    return []
                }
            }
            let from = try places.sourcePath(), goal = try places.targetPath()
            if plan.kind == .move { return steps + [.moved(from, goal, placing.mark)] }
            steps.append(.made(goal, print: placing.print, twin: from))
            return plan.kind == .copy ? steps : try steps + removeOriginal(places, reached, goal, placing.print, isAfterCrash, &late)
        }
    }

    /// The real one is still where it was, so only the empty one has the name.
    private func letGo(_ holding: (path: String, from: String), _ places: Places) throws {
        func place(_ path: String) throws -> Spot? {
            let (folder, name) = Worker.split(path), plan = places.plan
            for (planned, find) in [(plan.source, places.source), (plan.target, places.target), (plan.work ?? "", places.work), (plan.leaving ?? "", places.leaving)] where Worker.split(planned).folder == folder {
                return try find().map { Spot(folder: $0.folder, name: name) }
            }
            return nil
        }
        if try place(holding.from)?.facts() != nil, let held = try place(holding.path) { try hand.removeHolder(held.name, in: held.folder) }
    }

    /// Out of the hidden folder: to its place, or if that is taken by now, beside it.
    private func show(_ hidden: Spot, at place: Spot?) throws {
        guard let place else { throw Trouble.notThere }
        do { try hand.relocate(hidden.folder, hidden.name, to: place.folder, place.name) } catch Trouble.taken {
            try hand.relocate(hidden.folder, hidden.name, to: place.folder, try Names.free(place.name, in: place.folder, isFolder: hidden.facts()?.kind == .folder, isCopy: false))
        }
    }
    /// The original, if it waits to be removed, back to where it came from.
    private func comeBack(_ places: Places) throws { if let leaving = try places.leaving(), try leaving.facts() != nil { try show(leaving, at: places.source()) } }

    private func settleRemoval(_ places: Places, _ reached: Reached, _ isAfterCrash: Bool, _ late: inout Trouble?) throws -> [Step] {
        guard reached.isRemoving else { try comeBack(places); return [] }
        guard let leaving = try places.leaving() else { return [] }
        var removed = 0
        do { if try leaving.facts() != nil { try hand.remove(leaving.name, in: leaving.folder, force: true) { removed += 1; try course.add(1) } } } catch let trouble as Trouble {
            if try leaving.facts() != nil {
                // What can't be deleted, or was not when it was stopped, shows itself again.
                try comeBack(places)
                guard removed > 0 || isAfterCrash else { late = trouble; return [] }
                late = trouble == .stopped ? .stopped : .partDeleted
                return [.partGone(try places.sourcePath())]
            }
        }
        return [.removed(try places.sourcePath(), twin: places.plan.target.isEmpty ? nil : places.plan.target)]
    }

    private func settleRenaming(_ places: Places, _ reached: Reached) throws -> [Step] {
        // It may have been saved anew just before it was moved.
        let mark = reached.placing?.mark ?? places.plan.mark, name = Worker.name(places.plan.target)
        guard try mark.fits(places.target()?.facts()) || reached.placing != nil else { return [] }
        let isGone = try !mark.fits(places.source()?.facts()), isRenamed = try isGone || places.target()?.folder.names().contains { $0.utf8.elementsEqual(name.utf8) } == true
        return try isRenamed ? [.moved(places.sourcePath(), places.targetPath(), mark)] : []
    }

    private func isPlaced(_ placing: (mark: Mark, print: UInt64), _ places: Places) throws -> Bool {
        let there = try places.target()?.facts(), plan = places.plan
        if placing.mark.fits(there) { return true }
        // Someone has put something else there since. The old one is still ours to keep.
        if let old = plan.old, old.fits(try places.work()?.facts()) { return true }
        // Some disks give an item another number when it is renamed.
        guard plan.kind != .move, there != nil, let target = try places.target(), try places.work()?.facts() == nil else { return false }
        return try hand.fingerprint(target.folder, target.name) == placing.print
    }

    /// Not in its place, or no longer: back with it.
    private func takeBack(_ places: Places, _ placing: (mark: Mark, print: UInt64)?) throws {
        if let work = try places.work(), let there = try work.facts() {
            if let placing, !placing.mark.fits(there) { try show(work, at: places.target()) }
            else if places.plan.kind == .move { try show(work, at: places.source()) }
            else { try hand.remove(work.name, in: work.folder, force: true) }
        }
        // The original is never removed when the copy can't be seen.
        if places.plan.kind == .cross { try comeBack(places) }
    }

    /// What was replaced goes from the hidden folder to the Trash.
    private func putAwayOld(_ places: Places, _ placing: (mark: Mark, print: UInt64), _ reached: Reached) throws -> [Step] {
        guard let old = places.plan.old, let work = try places.work() else { return [] }
        let goal = try places.targetPath()
        guard let there = try work.facts() else { return [.trashed(goal, to: locate(old, near: try places.target()), old)] }
        // Newer than what the user was asked about: it must not go, unless the original is on its way already.
        if !old.fits(there), try placing.mark.fits(places.target()?.facts()), try places.leaving()?.facts() == nil, !reached.isRemoving { throw Trouble.changedMeanwhile }
        return [.trashed(goal, to: try putInTrash(work.folder, work.name), Mark(there))]
    }
    /// The old one gets its place again. False if it is no longer in the hidden folder.
    private func exchangeBack(_ places: Places, _ placing: (mark: Mark, print: UInt64)) throws -> Bool {
        guard let work = try places.work(), try work.facts() != nil, let target = try places.target() else { return false }
        try hand.swap(work.folder, work.name, with: target.folder, target.name)
        if places.plan.kind == .move { try show(work, at: places.source()) }
        // The copy could be seen for a moment. If someone has written into it, it stays, beside the other.
        else if try hand.fingerprint(work.folder, work.name) == placing.print { try hand.remove(work.name, in: work.folder, force: true) } else { try show(work, at: target) }
        try comeBack(places)
        return true
    }

    /// The last part of a move to another disk.
    /// `print`: what the copy was like when it was whole.
    private func removeOriginal(_ places: Places, _ reached: Reached, _ goal: String, _ print: UInt64, _ isAfterCrash: Bool, _ late: inout Trouble?) throws -> [Step] {
        // The original stays, so there are two now. Nothing is lost.
        guard reached.isRemoving else { try comeBack(places); return [] }
        let from = try places.sourcePath(), leaving = try places.leaving()
        if try leaving?.facts() == nil, let source = try places.source(), let there = try source.facts(), places.plan.mark.fits(there) {
            // It has come back already. If it is not the same as the copy any more, a part of it is gone.
            return try there.kind != .folder || hand.fingerprint(source.folder, source.name) == print ? [] : [.partGone(from)]
        }
        var removed = 0
        do { if let leaving, try leaving.facts() != nil { try hand.remove(leaving.name, in: leaving.folder, force: true) { removed += 1; try? course.add(1) } } } catch {
            try comeBack(places)
            late = .restStays
            return removed > 0 || isAfterCrash ? [.partGone(from)] : []
        }
        return [.removed(from, twin: goal)]
    }

    /// A folder of a note: at its path, or by its number wherever it is now. Nil if it is gone. If its disk is away, nothing can be said and the next start tries again.
    private func find(_ path: String, _ number: UInt64, _ disk: String) throws -> Folder? {
        // One whose disk is gone gives no facts any more.
        if let known = held[path], known.facts != nil { return known }
        var there: Folder?
        do { there = try Folder(path) } catch Trouble.notThere {}
        if let there, there.volume == disk, there.number == number { return there }
        let near = try there.flatMap { $0.volume == disk ? $0 : nil } ?? Folder(nearest: path)
        guard near.volume == disk else { throw Trouble.notThere }
        if near.can(0, VOL_CAP_FMT_PERSISTENTOBJECTIDS) { return near.path(ofItem: number).flatMap { try? Folder($0) } }
        // On such a disk the number may change by itself, and nobody knows the new path of a renamed folder.
        guard let there else { throw Trouble.notThere }
        return there
    }

    /// Asks the disk where the item with that number is.
    private func locate(_ mark: Mark, near: Spot?) -> String? {
        guard let path = near?.folder.path(ofItem: mark.number) else { return nil }
        let (folder, name) = Worker.split(path)
        return mark.fits((try? Folder(folder))?.facts(orNil: name)) ? path : nil
    }

    /// The items that were begun and not brought to an end.
    private static func open(_ lines: [Line]) -> [(plan: Plan, reached: Reached)] {
        var open: [(plan: Plan, reached: Reached)] = []
        for line in lines {
            switch line {
            case .begin(let plan): open.append((plan, Reached()))
            case .placing(let mark, let print): if !open.isEmpty { open[open.count - 1].reached.placing = (mark, print) }
            case .removing: if !open.isEmpty { open[open.count - 1].reached.isRemoving = true }
            case .done: _ = open.popLast()
            case .holding(let path, let from): if !open.isEmpty { open[open.count - 1].reached.holding = (path, from) }
            default: break
            }
        }
        return open
    }
    private func sortOut(_ lines: [Line]) throws {
        for case .workFolder(let path, let disk, let number) in lines { workFolders[path] = Hidden(name: Worker.name(path), parent: Worker.split(path).folder, number: number, disk: disk) }
        var late: Trouble?
        for (plan, reached) in Worker.open(lines).reversed() { try journal.add(.done(try settle(plan, reached, isAfterCrash: true, late: &late))) }
        guard cleanWorkFolders() else { throw Trouble.notThere }
    }

    // MARK: Working folders

    private func workFolder(in folder: Folder) throws -> Folder {
        let key = Worker.key(folder)
        if let known = workFolders[key] { return try Folder(known.name, in: folder) }
        let disk = folder.volume
        let name = mark + String(UInt32.random(in: 0 ... .max), radix: 36)
        try journal.add(.workFolder(folder.path(name), disk: disk, number: folder.number))
        try hand.makeFolder(name, in: folder, mode: 0o700)
        workFolders[key] = Hidden(name: name, parent: folder.path, number: folder.number, disk: disk, folder: folder)
        return try Folder(name, in: folder)
    }
    private static func key(_ folder: Folder) -> String { folder.facts.map { "\($0.device) \($0.number)" } ?? folder.path }
    /// They are empty when all is well. One that isn't stays, and so does the note of it.
    private func cleanWorkFolders() -> Bool {
        var isClean = true
        for key in Array(workFolders.keys) where !cleanWorkFolder(key) { isClean = false }
        workFolders = [:]
        return isClean
    }
    /// None may go along with an item that is moved or copied.
    private func clean(in path: String) { for (key, hidden) in workFolders { let parent = hidden.folder?.path ?? hidden.parent; if parent == path || parent.hasPrefix(path + "/") { cleanWorkFolder(key) } } }
    private func cleanWorkFolder(in folder: Folder) { cleanWorkFolder(Worker.key(folder)) }
    @discardableResult private func cleanWorkFolder(_ key: String) -> Bool {
        guard let hidden = workFolders[key] else { return true }
        do {
            // An open one can't be told from one whose disk is gone, unless the disk is asked.
            if let folder = try hidden.folder ?? find(hidden.parent, hidden.number, hidden.disk) {
                if hidden.folder != nil, folder.facts == nil { return false }
                // The Finder leaves its notes wherever it looks.
                if let inside = try? Folder(hidden.name, in: folder), try inside.names() == [".DS_Store"] { try hand.remove(".DS_Store", in: inside) }
                if try folder.facts(hidden.name) != nil { try hand.removeEmpty(hidden.name, in: folder) }
            }
        } catch { return false }
        workFolders[key] = nil
        return true
    }

    // MARK: Undo and redo

    /// Those that were refused. The next undo goes on with what came before them.
    private var passed: Set<Int> = []

    private func turnAround(_ role: ChangeNote.Role, _ goOn: @escaping () -> Bool, _ tell: @escaping (Progress) -> Void) -> Outcome? {
        let found: (number: Int, note: ChangeNote, items: [(number: Int, steps: [Step])])?
        do {
            found = try withLock {
                let all = role == .undo ? journal.undo : journal.redo
                // After the first one the last is tried again: perhaps it is possible now.
                if all.allSatisfy(passed.contains) { passed = [] }
                guard let number = all.last(where: { !passed.contains($0) }), let note = journal.note(number) else { return nil }
                return (number, note, journal.left(number))
            }
        } catch { return Outcome(problems: [.init(name: "", trouble: (error as? Trouble) ?? .busy)]) }
        guard let found else { return nil }
        func refused(_ name: String, _ trouble: Trouble) -> Outcome {
            passed.insert(found.number)
            return Outcome(title: found.note.title, problems: [.init(name: name, trouble: trouble)])
        }
        if found.note.isFinal == true { return refused(found.items.first?.steps.first.map { Worker.name($0.place) } ?? "", .gone) }
        tell(Progress(title: found.note.title, name: "", part: nil, done: 0, total: 0))
        do { try look(found.items.map(\.steps), goOn) } catch let problem as Refusal { return refused(problem.name, problem.trouble) } catch Trouble.stopped { return Outcome(title: found.note.title, isStopped: true) } catch { return refused("", .changedSince) }
        let outcome = run(ChangeNote(role: role, of: found.number, title: found.note.title), goOn, tell) { outcome in
            let sizes = found.items.map { self.size($0.steps) }
            self.course.total = sizes.reduce(0, +)
            var done: Int64 = 0
            for ((number, steps), size) in zip(found.items, sizes).reversed() {
                self.course.done = max(self.course.done, done)
                done += size
                self.course.name = steps.first.map { Worker.name($0.place) } ?? ""
                try self.course.add(0)
                try self.journal.add(.turning(number))
                do {
                    outcome.results += try self.turn(steps)
                    try self.journal.add(.turned)
                    outcome.count += 1
                } catch let trouble as Trouble {
                    try self.turnBack(self.journal.number)
                    if trouble == .stopped { throw trouble }
                    outcome.problems.append(.init(name: steps.first.map { Worker.name($0.place) } ?? "", trouble: trouble))
                }
            }
        }
        if outcome.count == 0, !outcome.problems.isEmpty { passed.insert(found.number) }
        return outcome
    }
    /// An item that was turned around only by half gets back to where it was. If even that fails, its steps stay noted, to be turned later.
    private func turnBack(_ number: Int) throws {
        guard let steps = journal.half(number) else { return }
        // It must not be stopped as well.
        let before = course
        course = Course()
        defer { course = before }
        if (try? turn(steps)) != nil { try journal.add(.back) }
    }
    /// What there is to do for the steps of one item: what comes back from another disk is copied and compared.
    private func size(_ steps: [Step]) -> Int64 {
        var size: Int64 = 1
        for case .removed(_, let twin?) in steps {
            let (parent, name) = Worker.split(twin)
            if let folder = try? Folder(parent) { try? hand.walk(folder, name) { _, f in size += ((f.kind == .file ? f.size : 0) + 1) * 2 } }
        }
        return size
    }
    private struct Refusal: Error { let name: String, trouble: Trouble }

    /// Before anything is undone: is everything still as it was left, and are the old places free?
    private func look(_ items: [[Step]], _ goOn: () -> Bool) throws {
        func facts(_ path: String) throws -> Facts? {
            let (folder, name) = Worker.split(path)
            do { return try Folder(folder).facts(name) } catch Trouble.notThere { return nil }
        }
        enum Expected { case print(UInt64), mark(Mark) }
        var here: [String: Expected] = [:], left: Set<String> = []
        /// All folders that have something of `here` or `left` in them, so that the many items without anything inside are done quickly.
        var above: Set<String> = []
        func ways(_ path: String) {
            var up = (path as NSString).deletingLastPathComponent
            while up.count > 1, above.insert(up).inserted { up = (up as NSString).deletingLastPathComponent }
        }
        func add(_ path: String, _ expected: Expected) { here[path] = expected; ways(path) }
        /// What was put into a folder goes with it when the folder goes; what was taken out of it is not missed there.
        func go(_ from: String, _ to: String?) {
            here[from] = nil
            if above.contains(from) {
                for path in Array(here.keys) where path.hasPrefix(from + "/") { if let to { add(to + path.dropFirst(from.count), here[path]!) }; here[path] = nil }
                left = left.filter { !$0.hasPrefix(from + "/") }
            }
            left.insert(from)
            ways(from)
        }
        /// A new folder that got more things later in the same change can only be compared when those are gone again; `turn` does that.
        func into(_ path: String) {
            var up = (path as NSString).deletingLastPathComponent
            while up.count > 1 { if case .print? = here[up] { here[up] = nil }; up = (up as NSString).deletingLastPathComponent }
        }
        for step in items.joined() {
            guard goOn() else { throw Trouble.stopped }
            into(step.place)
            switch step {
            case .made(let path, let print, _): left.remove(path); add(path, .print(print))
            case .moved(let from, let to, let mark): go(from, to); into(to); left.remove(to); add(to, .mark(mark))
            case .trashed(let from, let to, let mark):
                guard let to else { throw Refusal(name: Worker.name(from), trouble: .notThere) }
                do { _ = try facts(to) } catch Trouble.noPermission { throw Refusal(name: Worker.name(from), trouble: .trashClosed) }
                go(from, to); add(to, .mark(mark))
            case .removed(let path, let twin):
                guard twin != nil else { throw Refusal(name: Worker.name(path), trouble: .notThere) }
                go(path, nil)
            case .partGone(let path): throw Refusal(name: Worker.name(path), trouble: .partGone)
            }
        }
        for (path, expected) in here {
            guard goOn() else { throw Trouble.stopped }
            guard let now = try facts(path) else { throw Refusal(name: Worker.name(path), trouble: .notThere) }
            let (folder, name) = Worker.split(path), isAsLeft: Bool
            switch expected {
            case .print(let print): isAsLeft = try hand.fingerprint(Folder(folder), name) == print
            case .mark(let mark): isAsLeft = mark.fits(now)
            }
            guard isAsLeft else { throw Refusal(name: name, trouble: .changedSince) }
        }
        for path in left where here[path] == nil {
            guard let now = try facts(path) else { continue }
            // Only upper and lower case were changed: the item itself answers to its old name.
            let isItself = items.joined().contains { if case .moved(path, _, let mark) = $0 { return mark.fits(now) }; return false }
            if !isItself { throw Refusal(name: Worker.name(path), trouble: .taken) }
        }
    }

    /// Turns the steps of one item around, the last one first. Returns what is there again.
    private func turn(_ steps: [Step]) throws -> [String] {
        var results: [String] = []
        for step in steps.reversed() {
            switch step {
            case .made(let path, let print, let twin):
                let (parent, made) = Worker.split(path)
                guard try hand.fingerprint(Folder(parent), made) == print else { throw Trouble.changedSince }
                do { try trash(path) } catch Trouble.noTrash {
                    // No Trash on this disk. If the original is there and the same, the copy may go.
                    guard let twin else { throw Trouble.noTrash }
                    let (a, name) = Worker.split(twin), (b, other) = Worker.split(path)
                    try hand.compare(try Folder(a), name, try Folder(b), other, Course())
                    try delete(path, twin: twin, print: print)
                }
            case .moved(let from, let to, _): results.append(try move(to, to: from, replacing: nil))
            case .trashed(let from, let to, _):
                guard let to else { throw Trouble.notThere }
                results.append(try move(to, to: from, replacing: nil))
            case .removed(let path, let twin):
                guard let twin else { throw Trouble.notThere }
                results.append(try carry(.copy, twin, to: path, replacing: nil, isLast: true))
            case .partGone: throw Trouble.partGone
            }
        }
        return results
    }
}
