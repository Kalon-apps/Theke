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
                var damaged: [String] = []
                do {
                    try sortOut(journal.lines(number))
                    try turnBack(number)
                    damaged = try takeAwayDamaged(number)
                    guard cleanWorkFolders() else { return nil }
                    try journal.add(.end)
                } catch { return nil }   // The disk is away. The next start tries again.
                if journal.items(number).isEmpty { journal.forget(number) }
                return Interrupted(title: title, damaged: damaged)
            }
        }) ?? []
    }
    /// The end was not noted, so the disks may not have got everything that was written.
    private func takeAwayDamaged(_ number: Int) throws -> [String] {
        var names: [String] = []
        for (path, twin, mark, at) in journal.written(number) {
            let (a, name) = Worker.split(path), (b, other) = Worker.split(twin)
            guard let copy = try? Folder(a), let original = try? Folder(b), mark.fits(original.facts(orNil: other)), let print = try? hand.fingerprint(copy, name), let state = try? hand.isCutShort(copy, name, original, other, at: at), state.isCut else { continue }
            do { try trash(path) } catch Trouble.noTrash {
                guard !state.isMore else { continue }
                try delete(path, print: print)
            }
            try journal.add(.void(path))
            names.append(name)
        }
        return names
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

    /// One item that fails doesn't stop the others, unless all of them would fail.
    private func each(_ paths: [String], _ outcome: inout Outcome, _ work: (String) throws -> String?) throws {
        for path in paths {
            guard course.goOn() else { throw Trouble.stopped }
            do {
                if let result = try work(path) { outcome.results.append(result) }
                outcome.count += 1
            } catch Trouble.stopped { throw Trouble.stopped } catch let trouble as Trouble {
                outcome.problems.append(.init(name: Worker.name(path), trouble: trouble))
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

    /// Remembers an answer that shall hold for all that follow, for files and folders apart.
    private struct Answers {
        let ask: Ask
        var kept: [Bool: Conflict.Answer] = [:]
        init(_ ask: @escaping Ask) { self.ask = ask }
        mutating func answer(_ conflict: Conflict) -> Conflict.Answer {
            if let known = kept[conflict.canMerge], known != .replace || conflict.canReplace { return known }
            let (answer, forAll) = ask(conflict)
            if forAll { kept[conflict.canMerge] = answer }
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

    private func bring(_ path: String, _ target: Folder, isCopy: Bool, _ answers: inout Answers, _ outcome: inout Outcome) throws {
        guard course.goOn() else { throw Trouble.stopped }
        var name = Worker.name(path)
        do {
            let source = try Folder(Worker.split(path).folder)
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
                    switch answers.answer(conflict) {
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
            outcome.problems.append(.init(name: name, trouble: trouble))
            if trouble == .full { throw Trouble.stopped }
        }
    }

    /// The items of one folder go into another, one by one. What was not taken stays where it was.
    private func merge(_ parent: Folder, _ name: String, into target: Folder, isCopy: Bool, _ answers: inout Answers, _ outcome: inout Outcome) throws {
        let source = try Folder(name, in: parent)
        for child in try source.items().sorted(by: { $0.precomposedStringWithCanonicalMapping < $1.precomposedStringWithCanonicalMapping }) where child != ".DS_Store" { try bring(source.path(child), target, isCopy: isCopy, &answers, &outcome) }
        // An emptied folder goes to the Trash and is not removed, so that it comes back as it was.
        cleanWorkFolder(in: source)
        cleanWorkFolder(in: target)
        if !isCopy, try source.names().allSatisfy({ $0 == ".DS_Store" }) { try trash(source.path) }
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
        let steps: [Step]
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
            guard try hand.fingerprint(leaving, name) == before else { throw Trouble.originalStays }
            // Also when the power fails now, the copy is on its disk.
            try hand.writeOut(target)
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

    /// Looks at the disk, brings one item into a whole state and tells what has been done in the end.
    /// Once an item is in its place it is finished; before that it is taken back.
    /// `late` tells what went wrong although the item is in order.
    private func settle(_ plan: Plan, _ reached: Reached, isAfterCrash: Bool, late: inout Trouble?) throws -> [Step] {
        func open(_ path: String, _ number: UInt64, _ disk: String) throws -> (Folder, String)? {
            let (folder, name) = Worker.split(path)
            return try find(folder, number, disk).map { ($0, name) }
        }
        /// In the hidden folder of another.
        func within(_ parent: (Folder, String)?, _ path: String?) throws -> (Folder, String)? {
            guard let parent, let path else { return nil }
            let (folder, name) = Worker.split(path)
            do { return (try Folder(Worker.name(folder), in: parent.0), name) } catch Trouble.notThere { return nil }
        }
        func facts(_ at: (Folder, String)?) throws -> Facts? { try at.flatMap { try $0.0.facts($0.1) } }
        // Each is opened only when it is needed, since one of the two disks may be away.
        func source() throws -> (Folder, String)? { try open(plan.source, plan.sourceFolder, plan.sourceDisk) }
        func target() throws -> (Folder, String)? { plan.target.isEmpty || plan.kind == .remove ? nil : try open(plan.target, plan.targetFolder, plan.targetDisk) }
        func work() throws -> (Folder, String)? { try plan.work == nil ? nil : within(target(), plan.work) }
        func leaving() throws -> (Folder, String)? { try plan.leaving == nil ? nil : within(source(), plan.leaving) }
        /// Out of the hidden folder: to its place, or if that is taken by now, beside it.
        func show(_ from: (Folder, String), at place: (Folder, String)?) throws {
            guard let place else { throw Trouble.notThere }
            do { try hand.relocate(from.0, from.1, to: place.0, place.1) } catch Trouble.taken {
                try hand.relocate(from.0, from.1, to: place.0, try Names.free(place.1, in: place.0, isFolder: facts(from)?.kind == .folder, isCopy: false))
            }
        }
        /// Back to where it came from.
        func goBack(_ from: (Folder, String)) throws { try show(from, at: try source()) }
        /// The path as it is now, for the notes.
        func path(_ at: (Folder, String)?, _ planned: String) -> String { at.map { $0.0.path($0.1) } ?? planned }

        if let holding = reached.holding {
            func place(_ path: String) throws -> (Folder, String)? {
                let folder = Worker.split(path).folder
                for (planned, find) in [(plan.source, source), (plan.target, target), (plan.work ?? "", work), (plan.leaving ?? "", leaving)] where Worker.split(planned).folder == folder { return try find().map { ($0.0, Worker.name(path)) } }
                return nil
            }
            // The real one is still where it was, so only the empty one has the name.
            if try facts(place(holding.from)) != nil, let held = try place(holding.path) { try hand.removeHolder(held.1, in: held.0) }
        }

        switch plan.kind {
        case .trash:
            if plan.mark.fits(try facts(source())) { return [] }
            return [.trashed(plan.source, to: isAfterCrash ? locate(plan.mark, near: try source()) : nil, plan.mark)]

        case .remove:
            guard let leaving = try leaving(), try facts(leaving) != nil || reached.isRemoving else { return [] }
            if reached.isRemoving {
                var removed = 0
                do { if try facts(leaving) != nil { try hand.remove(leaving.1, in: leaving.0, force: true) { removed += 1; try course.add(1) } } } catch let trouble as Trouble {
                    if try facts(leaving) != nil {
                        // What can't be deleted, or was not when it was stopped, shows itself again.
                        try goBack(leaving)
                        guard removed > 0 || isAfterCrash else { late = trouble; return [] }
                        late = trouble == .stopped ? .stopped : .partDeleted
                        return [.partGone(path(try source(), plan.source))]
                    }
                }
                return [.removed(path(try source(), plan.source), twin: plan.target.isEmpty ? nil : plan.target)]
            }
            try goBack(leaving)
            return []

        case .move where plan.old == nil:
            // It may have been saved anew just before it was moved.
            let mark = reached.placing?.mark ?? plan.mark
            guard mark.fits(try facts(target())) || reached.placing != nil else { return [] }
            let isGone = try !mark.fits(facts(source())), isRenamed = try isGone || target()?.0.names().contains { $0.utf8.elementsEqual(Worker.name(plan.target).utf8) } == true
            return try isRenamed ? [.moved(path(source(), plan.source), path(target(), plan.target), mark)] : []

        case .move, .copy, .cross:
            var steps: [Step] = []
            var isPlaced = false
            if let placing = reached.placing {
                if placing.mark.fits(try facts(target())) { isPlaced = true }
                // Someone has put something else there since. The old one is still ours to keep.
                else if let old = plan.old, old.fits(try facts(work())) { isPlaced = true }
                // Some disks give an item another number when it is renamed.
                else if plan.kind != .move, let target = try target(), try target.0.facts(target.1) != nil, try facts(work()) == nil { isPlaced = try hand.fingerprint(target.0, target.1) == placing.print }
            }
            guard isPlaced, let placing = reached.placing else {
                // Not in its place, or no longer: back with it.
                if let work = try work(), let there = try facts(work) {
                    let isOurs = reached.placing.map { $0.mark.fits(there) } ?? true
                    if !isOurs { try show(work, at: try target()) } else if plan.kind == .move { try goBack(work) } else { try hand.remove(work.1, in: work.0, force: true) }
                }
                // The original is never removed when the copy can't be seen.
                if plan.kind == .cross, let leaving = try leaving(), try facts(leaving) != nil { try goBack(leaving) }
                return []
            }
            guard let target = try target() else { throw Trouble.notThere }
            let from = path(try source(), plan.source), goal = path(target, plan.target)
            if let old = plan.old, let work = try work() {
                if let there = try facts(work) {
                    do {
                        // Newer than what the user was asked about: it must not go, unless the original is on its way already.
                        if !old.fits(there), try placing.mark.fits(facts(target)), try facts(leaving()) == nil, !reached.isRemoving { throw Trouble.changedMeanwhile }
                        steps.append(.trashed(goal, to: try putInTrash(work.0, work.1), Mark(there)))
                    } catch let trouble as Trouble {
                        // No Trash for the old one: everything back as it was.
                        guard try facts(work) != nil else { throw trouble }
                        try hand.swap(work.0, work.1, with: target.0, target.1)
                        if plan.kind == .move { try goBack(work) }
                        // The copy could be seen for a moment. If someone has written into it, it stays, beside the other.
                        else if try hand.fingerprint(work.0, work.1) == placing.print { try hand.remove(work.1, in: work.0, force: true) } else { try show(work, at: target) }
                        if let leaving = try leaving(), try facts(leaving) != nil { try goBack(leaving) }
                        if !isAfterCrash { late = trouble }
                        return []
                    }
                } else { steps.append(.trashed(goal, to: locate(old, near: target), old)) }
            }
            if plan.kind == .move { return steps + [.moved(from, goal, placing.mark)] }
            steps.append(.made(goal, print: placing.print, twin: from))
            guard plan.kind == .cross, let leaving = try leaving() else { return steps }
            if reached.isRemoving {
                var removed = 0
                do { if try facts(leaving) != nil { try hand.remove(leaving.1, in: leaving.0, force: true) { removed += 1; try? course.add(1) } } } catch {
                    try goBack(leaving)
                    late = .restStays
                    return steps + (removed > 0 || isAfterCrash ? [.partGone(from)] : [])
                }
                return steps + [.removed(from, twin: goal)]
            }
            // The original stays, so there are two now. Nothing is lost.
            if try facts(leaving) != nil { try goBack(leaving) }
            return steps
        }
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
    private func locate(_ mark: Mark, near: (Folder, String)?) -> String? {
        guard let path = near?.0.path(ofItem: mark.number) else { return nil }
        let (folder, name) = Worker.split(path)
        return mark.fits((try? Folder(folder))?.facts(orNil: name)) ? path : nil
    }

    private func sortOut(_ lines: [Line]) throws {
        var open: [(plan: Plan, reached: Reached)] = []
        for line in lines {
            switch line {
            case .begin(let plan): open.append((plan, Reached()))
            case .placing(let mark, let print): if !open.isEmpty { open[open.count - 1].reached.placing = (mark, print) }
            case .removing: if !open.isEmpty { open[open.count - 1].reached.isRemoving = true }
            case .done: _ = open.popLast()
            case .holding(let path, let from): if !open.isEmpty { open[open.count - 1].reached.holding = (path, from) }
            case .workFolder(let path, let disk, let number): workFolders[path] = Hidden(name: Worker.name(path), parent: Worker.split(path).folder, number: number, disk: disk)
            default: break
            }
        }
        var late: Trouble?
        for (plan, reached) in open.reversed() { try journal.add(.done(try settle(plan, reached, isAfterCrash: true, late: &late))) }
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
            for (number, steps) in found.items.reversed() {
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
