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
    /// The hidden folder in each folder, and the disk it is on.
    private var workFolders: [String: (path: String, disk: String)] = [:]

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

    public func perform(_ change: Change, ask: @escaping Ask = { _ in (.stop, false) }, goOn: @escaping () -> Bool = { true }, tell: @escaping (Progress) -> Void = { _ in }) -> Outcome {
        run(ChangeNote(role: .change, of: nil, title: Worker.title(change), isFinal: Worker.isFinal(change)), goOn, tell) { outcome in
            var answers = Answers(ask)
            switch change {
            case .copy(let paths, let folder): try self.bring(paths, folder, isCopy: true, &answers, &outcome)
            case .move(let paths, let folder): try self.bring(paths, folder, isCopy: false, &answers, &outcome)
            case .trash(let paths): try self.each(paths, &outcome) { path in try self.trash(path); return nil }
            case .deleteForGood(let paths): try self.each(paths, &outcome) { path in try self.delete(path); return nil }
            case .rename(let path, let name): try self.each([path], &outcome) { path in
                if let trouble = Names.check(name) { throw trouble }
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
    public func undo(goOn: @escaping () -> Bool = { true }, tell: @escaping (Progress) -> Void = { _ in }) -> Outcome? { turnAround(.undo, goOn, tell) }
    public func redo(goOn: @escaping () -> Bool = { true }, tell: @escaping (Progress) -> Void = { _ in }) -> Outcome? { turnAround(.redo, goOn, tell) }

    /// Sorts out what a crash has left. Returns the titles of the changes that were interrupted. Called once at the start.
    public func recover() -> [String] {
        guard journal.exists else { return [] }
        return (try? withLock {
            journal.unended.compactMap { number in
                guard (try? journal.goOn(number)) != nil else { return nil }
                defer { journal.end() }
                let lines = journal.lines(number), title = journal.note(number)?.title
                do {
                    try sortOut(lines)
                    try journal.add(.end)
                } catch { return nil }   // The disk is away. The next start tries again.
                if journal.items(number).isEmpty { journal.forget(number) }
                return title
            }
        }) ?? []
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
                try journal.add(.end)
                // Where nothing was done, there is nothing to undo either.
                if journal.items(number).isEmpty { journal.forget(number) } else { journal.tidy() }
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
        for path in paths {
            let (parent, name) = Worker.split(path)
            guard let folder = try? Folder(parent), let facts = try? folder.facts(name), isCopy || facts.device != device else { continue }
            try? hand.walk(folder, name) { _, facts in
                let size = (facts.kind == .file ? facts.size : 0) + 1
                if facts.device != device { room += size }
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
                    case .merge:
                        guard conflict.canMerge else { throw Trouble.taken }
                        return try merge(source, name, into: Folder(name, in: target), isCopy: isCopy, &answers, &outcome)
                    }
                }
            }
            let new = target.path(goal), from = source.path(name)
            if isCopy { try copy(from, to: new, replacing: old) } else { _ = try move(from, to: new, replacing: old) }
            outcome.results.append(new)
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
        cleanWorkFolder(source.path)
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
    @discardableResult private func item(_ plan: Plan, _ work: (inout Reached) throws -> Void) throws -> [Step] {
        var reached = Reached()
        try journal.add(.begin(plan))
        var trouble: Trouble?
        do { try work(&reached) } catch let t as Trouble { trouble = t }
        let steps: [Step]
        do { steps = try settle(plan, reached, isAfterCrash: false, late: &trouble) } catch { throw trouble ?? (error as? Trouble) ?? .other(EIO) }
        try journal.add(.done(steps))
        if let trouble { throw trouble }
        return steps
    }
    /// How far one item had come.
    private struct Reached {
        var placing: (mark: Mark, print: UInt64)?
        var isRemoving = false
    }

    private func copy(_ from: String, to goal: String, replacing old: Facts?) throws { _ = try carry(.copy, from, to: goal, replacing: old) }

    /// Returns the path where it is now.
    private func move(_ from: String, to goal: String, replacing old: Facts?) throws -> String {
        let (parent, given) = Worker.split(from), (targetParent, new) = Worker.split(goal)
        let source = try Folder(parent), target = try Folder(targetParent), name = source.stored(given)
        guard let facts = try source.facts(name) else { throw Trouble.notThere }
        guard facts.device == target.facts?.device else { return try carry(.cross, from, to: goal, replacing: old) }
        var plan = Plan(kind: .move, source: source.path(name), target: target.path(new), mark: Mark(facts), old: old.map(Mark.init), sourceDisk: source.volume, targetDisk: target.volume)
        guard old != nil else {
            if name.utf8.elementsEqual(new.utf8), source.facts?.isSameItem(as: target.facts!) == true { return goal }
            try item(plan) { _ in try hand.relocate(source, name, to: target, new) }
            return goal
        }
        let work = try workFolder(in: target)
        plan.work = work.path(new)
        try item(plan) { reached in
            try hand.relocate(source, name, to: work, new)
            try journal.add(.placing(plan.mark, print: 0))
            reached.placing = (plan.mark, 0)
            try hand.swap(work, new, with: target, new)
        }
        return goal
    }

    /// Copy, and for another disk compare and remove the original.
    private func carry(_ kind: Plan.Kind, _ from: String, to goal: String, replacing old: Facts?) throws -> String {
        let (parent, given) = Worker.split(from), (targetParent, new) = Worker.split(goal)
        let source = try Folder(parent), target = try Folder(targetParent), name = source.stored(given)
        guard let facts = try source.facts(name) else { throw Trouble.notThere }
        let isMove = kind == .cross
        var before: UInt64 = 0, leaving: Folder?
        if isMove {
            // Everything that could keep the original from being taken away is looked at before the long copying.
            try hand.walk(source, name) { _, f in if f.isLocked { throw Trouble.locked } }
            before = try hand.fingerprint(source, name)
            leaving = try workFolder(in: source)
        }
        let work = try workFolder(in: target)
        let plan = Plan(kind: kind, source: source.path(name), target: target.path(new), work: work.path(new), leaving: leaving?.path(name), mark: Mark(facts), old: old.map(Mark.init), sourceDisk: source.volume, targetDisk: target.volume)
        course.isCareful = isMove
        try item(plan) { reached in
            try hand.copy(source, name, to: work, new, course)
            // A locked item can't be put into its place, so its copy isn't locked.
            if let copied = try work.facts(new), copied.isLocked { try hand.setFlags(new, in: work, copied.flags & ~Facts.locks) }
            if isMove {
                try hand.compare(source, name, work, new, course)
                guard try hand.fingerprint(source, name) == before else { throw Trouble.changedMeanwhile }
            }
            let ready = (mark: Mark(try work.facts(new)!), print: try hand.fingerprint(work, new))
            try journal.add(.placing(ready.mark, print: ready.print))
            reached.placing = ready
            if old != nil { try hand.swap(work, new, with: target, new) } else { try hand.relocate(work, new, to: target, new) }
            guard isMove, let leaving else { return }
            try hand.relocate(source, name, to: leaving, name)
            guard try hand.fingerprint(leaving, name) == before else { throw Trouble.changedMeanwhile }
            // Also when the power fails now, the copy is on its disk.
            try hand.writeOut(target)
            try journal.add(.removing)
            reached.isRemoving = true
        }
        return goal
    }

    /// `placed` is told where it is in the Trash.
    private func trash(_ path: String, placed: (String) -> Void = { _ in }) throws {
        let (parent, given) = Worker.split(path)
        let source = try Folder(parent), name = source.stored(given)
        guard let facts = try source.facts(name) else { throw Trouble.notThere }
        if facts.isLocked { throw Trouble.locked }
        try hand.check(source, name, "trash")
        let mark = Mark(facts), full = source.path(name)
        try journal.add(.begin(Plan(kind: .trash, source: full, mark: mark, sourceDisk: source.volume)))
        do {
            let place = try putInTrash(full)
            try journal.add(.done([.trashed(full, to: place, mark)]))
            placed(place)
        } catch let trouble as Trouble {
            if try source.facts(name) != nil { try journal.add(.done([])) } else { try journal.add(.done([.trashed(full, to: nil, mark)])) }
            throw trouble
        }
    }

    private func putInTrash(_ path: String) throws -> String {
        hand.beforeChange?("trash")
        do { return try trashCan.put(path) } catch let trouble as Trouble { throw trouble } catch { throw Trouble.noTrash }
    }

    private func delete(_ path: String) throws {
        let (parent, given) = Worker.split(path)
        let source = try Folder(parent), name = source.stored(given)
        guard let facts = try source.facts(name) else { throw Trouble.notThere }
        try hand.walk(source, name) { _, f in if f.isLocked { throw Trouble.locked } }
        course.name = name
        let work = try workFolder(in: source)
        // Out of sight in one step, so that nobody meets half a folder.
        try item(Plan(kind: .remove, source: source.path(name), leaving: work.path(name), mark: Mark(facts), sourceDisk: source.volume)) { reached in
            try hand.relocate(source, name, to: work, name)
            try journal.add(.removing)
            reached.isRemoving = true
        }
    }

    // MARK: Finishing or taking back

    /// Looks at the disk, brings one item into a whole state and tells what has been done in the end.
    /// Once an item is in its place it is finished; before that it is taken back.
    /// `late` tells what went wrong although the item is in order.
    private func settle(_ plan: Plan, _ reached: Reached, isAfterCrash: Bool, late: inout Trouble?) throws -> [Step] {
        /// Nil if the folder is gone. If its disk is away, nothing can be said and the next start tries again.
        func open(_ path: String?, _ disk: String) throws -> (Folder, String)? {
            guard let path else { return nil }
            var up = try Folder(nearest: path)
            guard up.volume == disk else { throw Trouble.notThere }
            let (folder, name) = Worker.split(path)
            do { up = try Folder(folder); return (up, name) } catch Trouble.notThere { return nil }
        }
        func facts(_ at: (Folder, String)?) throws -> Facts? { try at.flatMap { try $0.0.facts($0.1) } }
        // Each is opened only when it is needed, since one of the two disks may be away.
        func source() throws -> (Folder, String)? { try open(plan.source, plan.sourceDisk) }
        func target() throws -> (Folder, String)? { plan.target.isEmpty ? nil : try open(plan.target, plan.targetDisk) }
        func work() throws -> (Folder, String)? { try open(plan.work, plan.targetDisk) }
        func leaving() throws -> (Folder, String)? { try open(plan.leaving, plan.sourceDisk) }
        /// Back to where it came from.
        func goBack(_ from: (Folder, String)) throws {
            guard let source = try source() else { throw Trouble.notThere }
            try hand.relocate(from.0, from.1, to: source.0, source.1)
        }

        switch plan.kind {
        case .trash:
            if plan.mark.fits(try facts(source())) { return [] }
            return [.trashed(plan.source, to: isAfterCrash ? locate(plan.mark, near: try source()) : nil, plan.mark)]

        case .remove:
            guard let leaving = try leaving(), plan.mark.fits(try facts(leaving)) || reached.isRemoving else { return [] }
            if reached.isRemoving {
                do { if try facts(leaving) != nil { try hand.remove(leaving.1, in: leaving.0, force: true) } } catch let trouble as Trouble {
                    // What can't be deleted shows itself again.
                    try goBack(leaving)
                    late = trouble
                    return []
                }
                return [.removed(plan.source, twin: nil)]
            }
            try goBack(leaving)
            return []

        case .move where plan.old == nil:
            guard plan.mark.fits(try facts(target())) else { return [] }
            let isGone = try !plan.mark.fits(facts(source())), isRenamed = try isGone || isRenamedCase(plan)
            return isRenamed ? [.moved(plan.source, plan.target, plan.mark)] : []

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
                    if plan.kind == .move {
                        if plan.mark.fits(there) { try goBack(work) }
                    } else if reached.placing.map({ $0.mark.fits(there) }) ?? true { try hand.remove(work.1, in: work.0, force: true) }
                }
                // The original is never removed when the copy can't be seen.
                if plan.kind == .cross, let leaving = try leaving(), try facts(leaving) != nil { try goBack(leaving) }
                return []
            }
            guard let target = try target() else { throw Trouble.notThere }
            if let old = plan.old, let work = try work() {
                if old.fits(try facts(work)) {
                    do { steps.append(.trashed(plan.target, to: try putInTrash(work.0.path(work.1)), old)) } catch let trouble as Trouble {
                        // No Trash for the old one: everything back as it was.
                        guard try facts(work) != nil else { throw trouble }
                        if plan.kind == .move { guard try facts(source()) == nil else { throw trouble } }
                        try hand.swap(work.0, work.1, with: target.0, target.1)
                        if plan.kind == .move { try goBack(work) } else { try hand.remove(work.1, in: work.0, force: true) }
                        if isAfterCrash { return [] }
                        throw trouble
                    }
                } else { steps.append(.trashed(plan.target, to: locate(old, near: target), old)) }
            }
            if plan.kind == .move { return steps + [.moved(plan.source, plan.target, plan.mark)] }
            steps.append(.made(plan.target, print: placing.print, twin: plan.source))
            guard plan.kind == .cross, let leaving = try leaving() else { return steps }
            if reached.isRemoving {
                do { if try facts(leaving) != nil { try hand.remove(leaving.1, in: leaving.0, force: true) } } catch {
                    try goBack(leaving)
                    late = .restStays
                    return steps
                }
                return steps + [.removed(plan.source, twin: plan.target)]
            }
            // The original stays, so there are two now. Nothing is lost.
            if plan.mark.fits(try facts(leaving)) { try goBack(leaving) }
            return steps
        }
    }
    /// Only upper and lower case differ, so that the item answers to both names.
    private func isRenamedCase(_ plan: Plan) throws -> Bool {
        let (folder, name) = Worker.split(plan.target)
        return try Folder(folder).names().contains { $0.utf8.elementsEqual(name.utf8) }
    }

    /// Asks the disk where the item with that number is.
    private func locate(_ mark: Mark, near: (Folder, String)?) -> String? {
        guard let near else { return nil }
        var s = statfs(), buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) + 1)
        guard fstatfs(near.0.descriptor, &s) == 0, fsgetpath(&buffer, buffer.count, &s.f_fsid, mark.number) > 0 else { return nil }
        let path = String(cString: buffer), (folder, name) = Worker.split(path)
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
            case .workFolder(let path, let disk): workFolders[Worker.split(path).folder] = (path, disk)
            case .change, .end: break
            }
        }
        var late: Trouble?
        for (plan, reached) in open.reversed() { try journal.add(.done(try settle(plan, reached, isAfterCrash: true, late: &late))) }
        guard cleanWorkFolders() else { throw Trouble.notThere }
    }

    // MARK: Working folders

    private func workFolder(in folder: Folder) throws -> Folder {
        if let known = workFolders[folder.path] { return try Folder(known.path) }
        let disk = folder.volume
        let name = mark + String(UInt32.random(in: 0 ... .max), radix: 36)
        try journal.add(.workFolder(folder.path(name), disk: disk))
        try hand.makeFolder(name, in: folder, mode: 0o700)
        workFolders[folder.path] = (folder.path(name), disk)
        return try Folder(name, in: folder)
    }
    /// They are empty when all is well. One that isn't stays, and so does the note of it.
    private func cleanWorkFolders() -> Bool {
        var isClean = true
        for parent in Array(workFolders.keys) where !cleanWorkFolder(parent) { isClean = false }
        workFolders = [:]
        return isClean
    }
    @discardableResult private func cleanWorkFolder(_ parent: String) -> Bool {
        guard let (path, disk) = workFolders[parent] else { return true }
        do {
            let folder = try Folder(parent), name = Worker.name(path)
            guard folder.volume == disk else { return false }
            if try folder.facts(name) != nil { try hand.removeEmpty(name, in: folder) }
        } catch { return false }
        workFolders[parent] = nil
        return true
    }

    // MARK: Undo and redo

    private func turnAround(_ role: ChangeNote.Role, _ goOn: @escaping () -> Bool, _ tell: @escaping (Progress) -> Void) -> Outcome? {
        let found: (number: Int, title: String, items: [[Step]])?
        do {
            found = try withLock {
                guard let number = role == .undo ? journal.undo.last : journal.redo.last, let note = journal.note(number) else { return nil }
                return (number, note.title, journal.items(number))
            }
        } catch { return Outcome(problems: [.init(name: "", trouble: (error as? Trouble) ?? .busy)]) }
        guard let found else { return nil }
        do { try look(found.items) } catch let problem as Refusal {
            return Outcome(title: found.title, problems: [.init(name: problem.name, trouble: problem.trouble)])
        } catch { return Outcome(title: found.title, problems: [.init(name: "", trouble: .changedSince)]) }
        return run(ChangeNote(role: role, of: found.number, title: found.title), goOn, tell) { outcome in
            for steps in found.items.reversed() {
                guard self.course.goOn() else { throw Trouble.stopped }
                let name = steps.first.map { Worker.name(Worker.place($0)) } ?? ""
                do {
                    outcome.results += try self.turn(steps)
                    outcome.count += 1
                } catch Trouble.stopped { throw Trouble.stopped } catch let trouble as Trouble { outcome.problems.append(.init(name: name, trouble: trouble)) }
            }
        }
    }
    private struct Refusal: Error { let name: String, trouble: Trouble }
    private static func place(_ step: Step) -> String {
        switch step { case .made(let p, _, _), .moved(let p, _, _), .trashed(let p, _, _), .removed(let p, _): return p }
    }

    /// Before anything is undone: is everything still as it was left, and are the old places free?
    private func look(_ items: [[Step]]) throws {
        func facts(_ path: String) throws -> Facts? {
            let (folder, name) = Worker.split(path)
            do { return try Folder(folder).facts(name) } catch Trouble.notThere { return nil }
        }
        enum Expected { case print(UInt64), mark(Mark) }
        var here: [String: Expected] = [:], left: Set<String> = []
        /// What was put into a folder goes with it when the folder goes; what was taken out of it is not missed there.
        func go(_ from: String, _ to: String?) {
            here[from] = nil
            for path in here.keys where path.hasPrefix(from + "/") { if let to { here[to + path.dropFirst(from.count)] = here[path] }; here[path] = nil }
            left = left.filter { !$0.hasPrefix(from + "/") }
            left.insert(from)
        }
        /// A new folder that got more things later in the same change can only be compared when those are gone again; `turn` does that.
        func into(_ path: String) { for (known, expected) in here where path.hasPrefix(known + "/") { if case .print = expected { here[known] = nil } } }
        for step in items.joined() {
            into(Worker.place(step))
            switch step {
            case .made(let path, let print, _): left.remove(path); here[path] = .print(print)
            case .moved(let from, let to, let mark): go(from, to); into(to); left.remove(to); here[to] = .mark(mark)
            case .trashed(let from, let to, let mark):
                guard let to else { throw Refusal(name: Worker.name(from), trouble: .notThere) }
                do { _ = try facts(to) } catch Trouble.noPermission { throw Refusal(name: Worker.name(from), trouble: .trashClosed) }
                go(from, to); here[to] = .mark(mark)
            case .removed(let path, let twin):
                guard twin != nil else { throw Refusal(name: Worker.name(path), trouble: .notThere) }
                go(path, nil)
            }
        }
        for (path, expected) in here {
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

    /// Turns one item around, whole or not at all. Returns what is there again.
    private func turn(_ steps: [Step]) throws -> [String] {
        var results: [String] = [], turned: [() throws -> Void] = []
        do {
            for step in steps.reversed() {
                switch step {
                case .made(let path, let print, let twin):
                    let (parent, made) = Worker.split(path)
                    guard try hand.fingerprint(Folder(parent), made) == print else { throw Trouble.changedSince }
                    do {
                        let place = try putAway(path)
                        turned.append { _ = try self.move(place, to: path, replacing: nil) }
                    } catch Trouble.noTrash {
                        // No Trash on this disk. If the original is there and the same, the copy may go.
                        guard let twin else { throw Trouble.noTrash }
                        let (a, name) = Worker.split(twin), (b, other) = Worker.split(path)
                        try hand.compare(try Folder(a), name, try Folder(b), other, Course())
                        try delete(path)
                    }
                case .moved(let from, let to, _):
                    results.append(try move(to, to: from, replacing: nil))
                    turned.append { _ = try self.move(from, to: to, replacing: nil) }
                case .trashed(let from, let to, _):
                    guard let to else { throw Trouble.notThere }
                    results.append(try move(to, to: from, replacing: nil))
                    turned.append { try self.trash(from) }
                case .removed(let path, let twin):
                    guard let twin else { throw Trouble.notThere }
                    results.append(try carry(.copy, twin, to: path, replacing: nil))
                    turned.append { try self.trash(path) }
                }
            }
        } catch {
            for back in turned.reversed() { try? back() }
            throw error
        }
        return results
    }
    private func putAway(_ path: String) throws -> String {
        var place: String?
        try trash(path) { place = $0 }
        guard let place else { throw Trouble.notThere }
        return place
    }
}
