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
    /// A new file with these bytes.
    case write(Data, in: String, name: String)
    /// A new file that is a copy of a template.
    case fromTemplate(String, in: String, name: String)
    /// Each to its new name in the folder it is in, all or none. Names may change places.
    case renameMany([Renaming])
    /// A new folder with these in it.
    case gather([String], in: String, name: String)
    case alias([String], to: String)
    case link([String], to: String)
    /// Out of the Trash, to where they were.
    case putBack([PutBack])
    /// What was in the Trash when the window asked. Can't be undone.
    case emptyTrash([String])
    case compress([String], to: String, ArchiveKind)
    /// `only`: names inside of the archive, or everything.
    case extract([String], to: String, only: [String]? = nil, password: String? = nil)
    case attributes([String], Attributes)
}
public struct Renaming: Equatable, Sendable {
    public let path: String, name: String
    public init(_ path: String, to name: String) { (self.path, self.name) = (path, name) }
}
public struct PutBack: Equatable, Sendable {
    /// Where it lies in a Trash, and where it goes, with its old name.
    public let path: String, to: String
    /// Whether the folder it was in may be made again.
    public let makesFolder: Bool
    public init(_ path: String, to: String, makesFolder: Bool) { (self.path, self.to, self.makesFolder) = (path, to, makesFolder) }
}
public enum ArchiveKind: String, CaseIterable, Sendable { case zip, tarGz = "tar.gz", tarXz = "tar.xz", tar }
/// What is changed about files besides content and name, one thing at a time. All else about them stays, so many can be changed at once.
public enum Attributes: Equatable, Sendable {
    /// Of the nine bits rwxrwxrwx: those that are set and those that are taken away.
    case permissions(allow: UInt16 = 0, deny: UInt16 = 0)
    /// `add`: as macOS writes them, the name, a new line and the number of the colour. `remove`: only the names.
    case tags(add: [String] = [], remove: [String] = [])
    case lock(Bool)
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
    /// Whether the name of another one can be taken as well.
    public var canBeFollowed = true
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
    /// Folders as they were asked for, by their real paths, for those that are reached by a link.
    public var places: [String: String] = [:]
    /// Archives that need a password, or another one, by their paths. Two can have the same name.
    public var locked: [String] = []
}
extension Outcome {
    /// Of a change that was stopped before it began.
    public static func stopped(_ title: String) -> Outcome { Outcome(title: title, isStopped: true) }
}

/// The only part of the program that changes files. It works on the thread it is called on, one change at a time, and knows no window.
/// Each item is done whole or not at all, also when the program ends in the middle: `recover` sorts that out at the next start.
public final class Worker: @unchecked Sendable {
    public typealias Ask = (Conflict) -> (Conflict.Answer, forAll: Bool)
    let journal: Journal
    /// Where Home is, for links that may be relative.
    public var home = NSHomeDirectory()
    /// For items that belong to the administrator. Without it they are refused.
    public var administrator: AdministratorWindow?
    let trashCan: TrashCan
    let hand: Hand
    /// The start of the names of hidden working folders.
    let mark: String
    var course = Course()
    /// A hidden folder: its name, and the folder it is in, by path and number. That one is open unless the note of it was read after a crash.
    struct Hidden { let name: String, parent: String, number: UInt64, disk: String; var folder: Folder? }
    var workFolders: [String: Hidden] = [:]
    /// The copies to another disk that were noted together.
    private var coming: [String: Plan] = [:]
    /// The open folders of the item at hand, by the paths in its plan. They stay the right ones when somebody renames them.
    var held: [String: Folder] = [:]
    /// What `settle` found gone in part after a crash.
    var rests: [Interrupted.Rest] = []
    /// What had been replaced and got a name beside its old one, and what was changed since and therefore stays.
    var beside: [String] = [], changed: [String] = []
    /// Those that were refused. The next undo goes on with what came before them.
    var passed: Set<Int> = []
    /// The user has said yes to taking off what holds an item.
    var isLoosening = false { didSet { hand.mayUnprotect = isLoosening } }
    /// Asks for that when it is found out only on the way.
    var askToLoosen: ((Held) -> Bool)?
    /// What the user has said yes to in this change.
    var agreed = Held()
    /// Something comes back to where it was, so a read-only folder may take it. Otherwise nothing is put into one.
    var opensGoals = false
    /// What is open until the change is over.
    var opened: [Opened] = []
    /// What the item that is put back from the Trash gets again.
    var returning: (from: Marks, to: Marks)?

    public init(journal: String, trash: TrashCan, name: String, mayTouch: @escaping @Sendable (String) -> Bool = { Worker.belongsToUser($0) }) {
        (self.journal, trashCan, mark) = (Journal(folder: journal), trash, "." + name + "-")
        hand = Hand(mayTouch: mayTouch)
    }

    /// Whole disks, Home itself and the folders of macOS are never touched, whatever is asked.
    public static func belongsToUser(_ path: String) -> Bool {
        if path == "/" || path == NSHomeDirectory() || path == NSHomeDirectory() + "/Library" || path == NSHomeDirectory() + "/.Trash" { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if parts.count == 2, parts[0] == "Volumes" || parts[0] == "Users" { return false }
        // The Trash of a disk, and in it the one of each user.
        if parts.count < 5, parts.count > 2, parts[0] == "Volumes", parts[2] == ".Trashes" { return false }
        if parts.count == 1 { return !["System", "Library", "Applications", "Users", "Volumes", "bin", "sbin", "usr", "etc", "var", "tmp", "private", "dev", "cores", "opt", "home"].contains(parts[0]) }
        return !["System", "bin", "sbin", "dev"].contains(parts[0]) && !(parts[0] == "usr" && parts[1] != "local")
    }

    // MARK: Asked by the window

    /// Folders can lie deeper in each other than the small stack of a queue allows.
    func withRoom<T>(_ work: @escaping () -> T) -> T {
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: T?
        let thread = Thread { autoreleasepool { result = work() }; gate.signal() }
        thread.stackSize = 128 << 20
        thread.qualityOfService = .userInitiated
        thread.start()
        gate.wait()
        return result!
    }

    /// Which item is under a path, whatever its name.
    public struct Identity: Equatable, Sendable {
        let number: UInt64, device: Int32
        init(_ facts: Facts) { (number, device) = (facts.number, facts.device) }
    }
    public static func identities(of paths: [String]) -> [String: Identity] {
        paths.reduce(into: [:]) { all, path in if case let (parent, name) = Worker.split(path), let facts = (try? Folder(parent))?.facts(orNil: name) { all[path] = Identity(facts) } }
    }

    /// `confirmed`: what the user has seen under these paths in a question before.
    /// `loosen` is asked once, before anything is done, whether what holds some of the items may be taken off. If not, nothing is done. Without it they are refused.
    public func perform(_ change: Change, ask: @escaping Ask = { _ in (.stop, false) }, loosen: ((Held) -> Bool)? = nil, confirmed: [String: Identity] = [:], goOn: @escaping () -> Bool = { true }, tell: @escaping (Progress) -> Void = { _ in }) -> Outcome {
        passed = []
        // Something else by now than what the user has seen in the question.
        for (path, one) in confirmed { if case let (parent, name) = Worker.split(path), let now = (try? Folder(parent))?.facts(orNil: name), Identity(now) != one { return Outcome(title: Worker.title(change), problems: [.init(name: name, trouble: .replacedMeanwhile)]) } }
        // What was allowed when it was thrown away is allowed when its return is undone.
        isLoosening = if case .putBack(let all) = change, case let lost = allLost() { all.contains { self.lost($0.path, lost) != nil } } else { false }
        agreed = Held()
        askToLoosen = loosen
        defer { askToLoosen = nil }
        if let loosen, case let held = held(change), !held.isEmpty {
            guard loosen(held) else { return .stopped(Worker.title(change)) }
            isLoosening = true
            agreed = held
        }
        defer { hand.administrator = nil }
        do {
            let foreign = try foreignItems(change)
            let isBack = if case .putBack = change { true } else { false }
            try callAdministrator(foreign, isBack ? Worker.sentence(foreign) : Worker.title(change))
        } catch Trouble.stopped { return .stopped(Worker.title(change)) } catch { return Outcome(title: Worker.title(change), problems: [problem(error)]) }
        return withRoom { self.carryOut(change, ask, goOn, tell) }
    }
    private func carryOut(_ change: Change, _ ask: @escaping Ask, _ goOn: @escaping () -> Bool, _ tell: @escaping (Progress) -> Void) -> Outcome {
        let makesRoom = switch change { case .trash, .deleteForGood, .emptyTrash: true; default: false }
        return run(ChangeNote(role: .change, of: nil, title: Worker.title(change), isFinal: Worker.isFinal(change), isLoosening: isLoosening ? true : nil), makesRoom: makesRoom, goOn, tell) { outcome in
            var answers = Answers(ask)
            switch change {
            case .copy(let paths, let folder): try self.bring(paths, folder, isCopy: true, &answers, &outcome)
            case .move(let paths, let folder): try self.bring(Worker.roots(paths), folder, isCopy: false, &answers, &outcome)
            case .trash(let paths): try self.each(Worker.roots(paths), &outcome) { path in try self.trash(path); return nil }
            case .deleteForGood(let paths): try self.deleteAll(Worker.roots(paths), &outcome, title: Worker.title(change))
            case .rename(let path, let name):
                let folder = Worker.split(path).folder
                if let real = try? Folder(folder).path { outcome.places[real] = folder }
                try self.each([path], &outcome) { path in
                    if let trouble = Names.check(name, was: Worker.name(path)) { throw trouble }
                    return try self.move(path, to: Worker.join(folder, name), replacing: nil)
                }
            case .write(let data, let folder, let name): try self.write(data, folder, name, &outcome)
            case .fromTemplate(let template, let folder, let name): try self.copyTemplate(template, folder, name, &outcome)
            case .renameMany(let all): try self.renameMany(all, &outcome)
            case .gather(let paths, let folder, let name): try self.gather(Worker.roots(paths), folder, name, &outcome)
            case .alias(let paths, let folder), .link(let paths, let folder): try self.link(paths, folder, isAlias: { if case .alias = change { return true }; return false }(), &outcome)
            case .putBack(let all): try self.putBack(all, &answers, &outcome)
            case .emptyTrash(let paths): try self.emptyTrash(paths, &outcome)
            case .compress(let paths, let goal, let kind): try self.compress(Worker.roots(paths), goal, kind, &outcome)
            case .extract(let archives, let folder, let only, let password): try self.extract(archives, folder, only, password, &outcome)
            case .attributes(let paths, let attributes): try self.set(attributes, paths, &outcome)
            case .newFolder(let folder, let name), .newFile(let folder, let name): try self.each([Worker.join(folder, name)], &outcome) { path in
                if let trouble = Names.check(name) { throw trouble }
                // Noted before it is there, so that nothing stands there of which nobody knows.
                try self.makeNew(try Folder(folder).path(name)) { work, name in if case .newFolder = change { try self.hand.makeFolder(name, in: work) } else { try self.hand.makeFile(name, in: work) } }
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

    // MARK: One change

    func withLock<T>(_ work: () throws -> T) throws -> T {
        try journal.takeLock()
        defer { journal.unlock() }
        return try work()
    }

    /// `makesRoom`: it takes things away, so it must also be possible on a full disk.
    func run(_ note: ChangeNote, makesRoom: Bool = false, _ goOn: @escaping () -> Bool, _ tell: @escaping (Progress) -> Void, _ work: @escaping (inout Outcome) throws -> Void) -> Outcome {
        var outcome = Outcome()
        outcome.title = note.title
        opened = []
        course = Course(goOn: goOn) { c in
            tell(Progress(title: note.title, name: c.name, part: c.total > 0 ? min(1, Double(c.done) / Double(c.total)) : nil, done: c.done, total: c.total))
        }
        do {
            try withLock {
                let number = try journal.begin(note, makesRoom: makesRoom)
                defer { journal.end() }
                do { try work(&outcome) } catch Trouble.stopped { outcome.isStopped = true } catch let trouble as Trouble { outcome.problems.append(problem("", trouble)) } catch let refusal as Refusal { outcome.problems.append(.init(name: refusal.name, trouble: refusal.trouble)) }
                guard case let (isClean, isClosed) = (cleanWorkFolders(), closeOpened()), isClean, isClosed, !journal.isOpen(number) else { return }
                if course.hasWritten { outcome.results.first.map { _ = sync_volume_np($0, SYNC_VOLUME_WAIT | SYNC_VOLUME_FULLSYNC) } }
                try journal.add(.end)
                // Where nothing was done, there is nothing to undo either.
                if journal.items(number).isEmpty { journal.forget(number) } else { journal.load(); journal.tidy() }
            }
        } catch let trouble as Trouble { outcome.problems.append(.init(name: "", trouble: trouble)) } catch { outcome.problems.append(.init(name: "", trouble: .other(EIO))) }
        return outcome
    }

    func problem(_ error: Error) -> Outcome.Problem { if let refusal = error as? Refusal { .init(name: refusal.name, trouble: refusal.trouble) } else { .init(name: "", trouble: error as? Trouble ?? .guarded) } }
    /// If a single one deep in a folder was the reason, that is named.
    func problem(_ name: String, _ trouble: Trouble) -> Outcome.Problem {
        defer { hand.culprit = [] }
        let isAboutAll = [.partDeleted, .restStays, .originalStays, .partGone, .diskGone].contains(trouble)
        return .init(name: isAboutAll || hand.culprit.isEmpty ? name : hand.culprit.joined(separator: "/"), trouble: trouble)
    }

    /// One item that fails doesn't stop the others, unless all of them would fail.
    func each(_ paths: [String], _ outcome: inout Outcome, _ work: (String) throws -> String?) throws {
        for path in paths {
            guard course.goOn() else { throw Trouble.stopped }
            hand.culprit = []
            do {
                if let result = try work(path) { outcome.results.append(result) }
                outcome.count += 1
            } catch Trouble.stopped { throw Trouble.stopped } catch let trouble as Trouble {
                outcome.problems.append(problem(Worker.name(path), trouble))
                if case .password = trouble { outcome.locked.append(path) }
                if trouble == .full { throw Trouble.stopped }
            }
        }
    }

    func deleteAll(_ paths: [String], _ outcome: inout Outcome, title: String) throws {
        var held = Held(), foreign: Foreign = []
        for path in paths {
            let (parent, given) = Worker.split(path)
            guard let folder = try? Folder(parent), case let name = folder.stored(given), let facts = folder.facts(orNil: name) else { continue }
            let full = folder.path(name)
            var isAny = false, isForeign = needsAdministrator(folder, name, facts), last = facts
            // Also something in it can be the administrator's, or not even be read.
            let maySearch = administrator?.helper != nil && Worker.isForAdministrator(full, home: home)
            do { try hand.walk(folder, name) { below, f in
                course.total += 1
                last = f
                isAny = isAny || !below.isEmpty && isHeld(full + below, f)
                if maySearch, !isForeign, isForeignInside(full + below, f) { isForeign = true }
            } } catch Trouble.noPermission { if maySearch, !last.isOwn { isForeign = true } } catch {}
            if isAny { held.inside.append(full) }
            if isForeign { foreign.append((path, facts, nil)) }
        }
        hand.culprit = []
        // All of them in one question, before the first one goes; macOS's window comes after that.
        try agree(held)
        try callAdministrator(foreign, title)
        try each(paths, &outcome) { path in try self.delete(path); return nil }
    }

    static func isFinal(_ change: Change) -> Bool { switch change { case .deleteForGood, .emptyTrash: true; default: false } }
    public static func title(_ change: Change) -> String {
        func what(_ paths: [String]) -> String { paths.count == 1 ? "“\(name(paths[0]))”" : "\(paths.count) items" }
        switch change {
        case .copy(let paths, let to): return "Copy \(what(paths)) to “\(name(to))”"
        case .move(let paths, let to): return "Move \(what(paths)) to “\(name(to))”"
        case .trash(let paths): return "Move \(what(paths)) to the Trash"
        case .deleteForGood(let paths): return "Delete \(what(paths)) permanently"
        case .rename(let path, let new): return "Rename \(what([path])) to “\(new)”"
        case .newFolder(_, let name): return "New folder “\(name)”"
        case .newFile(_, let name), .fromTemplate(_, _, let name): return "New file “\(name)”"
        case .write(_, _, let name): return "Paste “\(name)”"
        case .renameMany(let all): return "Rename \(what(all.map(\.path)))"
        case .gather(let paths, _, let name): return "Move \(what(paths)) to the new folder “\(name)”"
        case .alias(let paths, _): return "Make an alias of \(what(paths))"
        case .link(let paths, _): return "Create a symbolic link to \(what(paths))"
        case .putBack(let all): return "Put \(what(all.map(\.to))) back"
        case .emptyTrash: return "Empty Trash"
        case .compress(let paths, let goal, _): return "Compress \(what(paths)) into “\(name(goal))”"
        case .extract(let archives, let folder, let only, _): return "Extract \(only.map(what).map { $0 + " from " } ?? "")\(what(archives)) to “\(name(folder))”"
        case .attributes(let paths, .permissions): return "Change the permissions of \(what(paths))"
        case .attributes(let paths, .tags): return "Change the tags of \(what(paths))"
        case .attributes(let paths, .lock(let isLocked)): return "\(isLocked ? "Lock" : "Unlock") \(what(paths))"
        }
    }
    /// The same once it is done: "Copy" becomes "Copied".
    public static func doneTitle(_ title: String) -> String {
        for (now, then) in [("Copy ", "Copied "), ("Move ", "Moved "), ("Delete ", "Deleted "), ("Rename ", "Renamed "), ("Make ", "Made "), ("Create ", "Created "), ("Empty ", "Emptied "), ("Compress ", "Compressed "), ("Extract ", "Extracted "), ("Change ", "Changed "), ("Paste ", "Pasted "), ("Lock ", "Locked "), ("Unlock ", "Unlocked ")] where title.hasPrefix(now) { return then + title.dropFirst(now.count) }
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
    /// In nanoseconds since 1970, as the dates of files.
    static func now() -> Int64 { Int64(clock_gettime_nsec_np(CLOCK_REALTIME)) }
    static func name(_ path: String) -> String { (path as NSString).lastPathComponent }
    static func join(_ folder: String, _ name: String) -> String { folder == "/" ? "/" + name : folder + "/" + name }
    static func split(_ path: String) -> (folder: String, name: String) { ((path as NSString).deletingLastPathComponent, name(path)) }

    // MARK: Copy and move with conflicts

    /// Remembers an answer that shall hold for all that follow of the same kind: files on files, folders on folders, one on the other.
    struct Answers {
        let ask: Ask
        var kept: [[Bool]: Conflict.Answer] = [:]
        /// What came with this change. It is not replaced by the next one without asking.
        var arrived: Set<String> = []
        /// How many are still to come, here and in the folders above.
        var toCome = 0
        init(_ ask: @escaping Ask) { self.ask = ask }
        /// By itself, or in a folder.
        private func hasArrived(_ path: String) -> Bool {
            var up = path
            while up.count > 1 { if arrived.contains(up) { return true }; up = (up as NSString).deletingLastPathComponent }
            return false
        }
        mutating func answer(_ conflict: Conflict) -> Conflict.Answer {
            let kinds = [conflict.sourceFacts, conflict.targetFacts].map { $0.kind == .folder }
            if let known = kept[kinds], known != .merge || conflict.canMerge, known != .replace || conflict.canReplace && !hasArrived(conflict.target) { return known }
            let (answer, forAll) = ask(conflict)
            if forAll { kept[kinds] = answer }
            return answer
        }
    }

    private func bring(_ paths: [String], _ folder: String, isCopy: Bool, _ answers: inout Answers, _ outcome: inout Outcome) throws {
        let target = try Folder(folder)
        outcome.places[target.path] = folder
        try measure(paths, target, isCopy: isCopy)
        var noted = 0
        defer { coming = [:] }
        for (i, path) in paths.enumerated() {
            if isCopy, i == noted { noted = try announce(paths, from: i, target) }
            answers.toCome = paths.count - 1 - i
            try bring(path, target, isCopy: isCopy, &answers, &outcome)
        }
    }

    /// What there is to do, for the progress, and whether there is room for it.
    private func measure(_ paths: [String], _ target: Folder, isCopy: Bool) throws {
        guard let device = target.facts?.device else { return }
        var room: Int64 = 0, held = Held()
        let hasHoles = target.can(0, VOL_CAP_FMT_SPARSE_FILES)
        for path in paths {
            let (parent, name) = Worker.split(path)
            guard let folder = try? Folder(parent), let facts = try? folder.facts(name), isCopy || facts.device != device else { continue }
            var isAny = false
            let full = folder.path(folder.stored(name)), leaves = !isCopy && facts.device != device
            try? hand.walk(folder, name) { below, facts in
                isAny = isAny || leaves && !below.isEmpty && isHeld(full + below, facts)
                let size = (facts.kind == .file ? facts.size : 0) + 1
                if facts.device != device { room += facts.kind == .file && hasHoles ? facts.room + 1 : size }
                course.total += facts.device != device && !isCopy ? size * 2 : size
                guard course.goOn() else { throw Trouble.stopped }
            }
            if isAny { held.inside.append(full) }
        }
        try agree(held)
        if room > 0, target.room < room, target.mostRoom < room { throw Trouble.full }
    }

    /// `isMerging`: it was said for the folder it is in that the two become one, so that holds for the folders in it too.
    func bring(_ path: String, _ target: Folder, isCopy: Bool, as wanted: String? = nil, isMerging: Bool = false, _ answers: inout Answers, _ outcome: inout Outcome) throws {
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
            var goal = wanted ?? name, old: Facts?
            if let taken = try target.facts(goal) {
                if isSamePlace { goal = try Names.free(goal, in: target, isFolder: facts.kind == .folder, isCopy: true) } else {
                    // A folder can't make room for something that is inside of it.
                    let isAbove = taken.kind == .folder ? try Worker.isInside(source, taken) : false
                    // To copy it needs no rights. Of what is in it nothing was agreed to, so two such folders don't become one.
                    let isForeign = !isCopy && needsAdministrator(source, name, facts)
                    let conflict = Conflict(source: path, target: target.path(target.stored(goal)), sourceFacts: facts, targetFacts: taken,
                                            canReplace: !isAbove && !isForeign && !needsAdministrator(target, target.stored(goal), taken) && reason(target, target.stored(goal)) != .protected && Worker.canSwap(target) && trashCan.isThere(for: target.path), canMerge: wanted == nil && facts.kind == .folder && taken.kind == .folder && !isAbove && !isForeign, canBeFollowed: answers.toCome > 0)
                    switch isMerging && conflict.canMerge ? .merge : answers.answer(conflict) {
                    case .stop: throw Trouble.stopped
                    case .skip: outcome.skipped += 1; return
                    case .keepBoth: goal = try Names.free(goal, in: target, isFolder: facts.kind == .folder, isCopy: false)
                    case .replace:
                        guard conflict.canReplace else { throw Trouble.cannotReplace }
                        if taken.isLocked { throw Trouble.oldLocked }
                        if Worker.holdsDisk(target.path(goal)) { throw Trouble.holdsDisk }
                        old = taken
                        // As the old one is spelled (ä in one letter or two, upper or lower case), so that undo gives that back.
                        goal = target.stored(goal)
                    case .merge:
                        guard conflict.canMerge else { throw Trouble.taken }
                        return try merge(source, name, into: Folder(name, in: target), isCopy: isCopy, isFirst: !isMerging, &answers, &outcome)
                    }
                }
            }
            let new = target.path(goal), from = source.path(name)
            let there = try isCopy ? carry(.copy, from, to: new, replacing: old) : move(from, to: new, replacing: old)
            outcome.results.append(there)
            answers.arrived.insert(there)
            outcome.count += 1
        } catch Trouble.stopped { throw Trouble.stopped } catch let trouble as Trouble {
            // A folder gives no facts any more when its disk was pulled out.
            let isGone = target.facts == nil || parent.map { $0.facts == nil } == true
            outcome.problems.append(problem(name, isGone ? .diskGone : trouble))
            if trouble == .full || isGone { throw Trouble.stopped }
        }
    }

    /// Notes the next copies to another disk as a group. The first one is alone, so that it starts at once, and each group is twice as large.
    /// One that turns out otherwise, such as with another name, becomes a group of its own. Returns where the next group begins.
    private func announce(_ paths: [String], from start: Int, _ target: Folder) throws -> Int {
        let end = min(paths.count, start + min(start + 1, 128)), disk = target.volume
        guard disk != journal.disk else { return paths.count }
        var plans: [Plan] = [], folders: [String: Folder] = [:], names: Set<String> = []
        for path in paths[start..<end] {
            let (parent, given) = Worker.split(path)
            guard let source = try? folders[parent] ?? Folder(parent) else { continue }
            folders[parent] = source
            let name = source.stored(given)
            // Two whose names differ only in their case may be one name there.
            guard let facts = try? source.facts(name), target.facts(orNil: name) == nil, names.insert(name.precomposedStringWithCanonicalMapping.lowercased()).inserted else { continue }
            plans.append(Plan(kind: .copy, source: source.path(name), target: target.path(name), work: try workFolder(in: target).path(name), mark: Mark(facts),
                              sourceDisk: source.volume, targetDisk: disk, sourceFolder: source.number, targetFolder: target.number))
        }
        if !plans.isEmpty { try journal.add(.coming(plans, at: Worker.now())) }
        for plan in plans { coming[plan.target] = plan }
        return end
    }

    /// The items of one folder go into another, one by one. What was not taken stays where it was.
    private func merge(_ parent: Folder, _ name: String, into target: Folder, isCopy: Bool, isFirst: Bool, _ answers: inout Answers, _ outcome: inout Outcome) throws {
        let source = try Folder(name, in: parent), before = outcome.count
        // What is in the folders one of the two has as well is asked about too, before the first item goes.
        if !isCopy, isFirst { try agree(heldInMerge(source, target)) }
        let children = try source.items().filter { $0 != ".DS_Store" }.sorted { $0.precomposedStringWithCanonicalMapping < $1.precomposedStringWithCanonicalMapping }, after = answers.toCome
        let paths = children.map(source.path)
        var noted = 0
        for (i, path) in paths.enumerated() {
            if isCopy, i == noted { noted = try announce(paths, from: i, target) }
            answers.toCome = after + children.count - 1 - i
            try bring(path, target, isCopy: isCopy, isMerging: true, &answers, &outcome)
        }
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
    @discardableResult func item(_ plan: Plan, _ source: Folder, _ target: Folder? = nil, _ work: (inout Reached) throws -> Void) throws -> [Step] {
        var reached = Reached()
        held[Worker.split(plan.source).folder] = source
        if let target { held[Worker.split(plan.target).folder] = target }
        hand.onHolding = { [journal] in try journal.add(.holding($0, from: $1)) }
        defer { held = [:]; hand.onHolding = nil }
        journal.isElsewhere = (plan.kind == .cross || plan.old != nil) && (plan.sourceDisk != journal.disk || plan.targetDisk != journal.disk)
        defer { journal.isElsewhere = false }
        try journal.add(.begin(plan))
        var trouble: Trouble?
        do { try work(&reached) } catch let t as Trouble { trouble = t }
        let steps: [Step], culprit = hand.culprit
        defer { if !culprit.isEmpty { hand.culprit = culprit } }
        do { steps = try settle(plan, reached, isAfterCrash: false, late: &trouble) } catch { throw trouble ?? (error as? Trouble) ?? .other(EIO) }
        try journal.add(.done(steps))
        forget(steps)
        // The copy is in its place already, whatever kept the original from going.
        if plan.kind == .cross, trouble != nil, trouble != .restStays, !steps.isEmpty, !steps.contains(where: { if case .removed = $0 { return true }; return false }) { throw Trouble.originalStays }
        if let trouble { throw trouble }
        // Nothing is called done that can't be seen.
        guard !steps.isEmpty else { throw Trouble.changedMeanwhile }
        if plan.kind == .cross, !steps.contains(where: { if case .removed = $0 { return true }; return false }) { throw Trouble.originalStays }
        return steps
    }
    /// Returns the path where it is now.
    /// `changing`: what it gets on the way, such as the protection that it had before it went to the Trash.
    func move(_ from: String, to goal: String, replacing old: Facts?, changing: (from: Marks, to: Marks)? = nil) throws -> String {
        let (parent, given) = Worker.split(from), (targetParent, new) = Worker.split(goal)
        let source = try Folder(parent), target = try Folder(targetParent), name = source.stored(given)
        guard let facts = try source.facts(name) else { throw Trouble.notThere }
        guard facts.device == target.facts?.device else { return try carry(.cross, from, to: goal, replacing: old) }
        try open(source)
        if opensGoals { try open(target) }
        var plan = Plan(kind: .move, source: source.path(name), target: target.path(new), mark: Mark(facts), old: old.map(Mark.init), sourceDisk: source.volume, targetDisk: target.volume, sourceFolder: source.number, targetFolder: target.number, loosening: try loosening(source, name, facts))
        var now: Marks?
        if let changing = changing ?? returning {
            let marks = try hand.marks(name, in: source, withTags: false, withAccess: true)
            now = marks
            plan.loosening = Loosening(start: beforeOpening(facts, marks), open: plan.loosening?.open ?? marks, end: marks.changed(from: changing.from, to: changing.to))
        }
        func loosen() throws { if let l = plan.loosening { try hand.bring(name, in: source, from: now ?? l.start, to: l.open) } }
        guard old != nil else {
            if name.utf8.elementsEqual(new.utf8), source.facts?.isSameItem(as: target.facts!) == true { return goal }
            try item(plan, source, target) { reached in
                try loosen()
                try take(source, name, to: target, new)
                if let now = try target.facts(new) { reached.placing = (Mark(now), 0) }
            }
            return target.path(new)
        }
        let work = try workFolder(in: target)
        plan.work = work.path(new)
        try item(plan, source, target) { reached in
            try loosen()
            try take(source, name, to: work, new)
            // It may have been saved anew at the last moment.
            let mark = try work.facts(new).map(Mark.init) ?? plan.mark
            try journal.add(.placing(mark, print: 0))
            reached.placing = (mark, 0)
            reached.old = old
            guard try target.facts(new) == old else { throw Trouble.changedMeanwhile }
            try hand.swap(work, new, with: target, new)
        }
        return target.path(new)
    }

    /// Copy, and for another disk compare and remove the original.
    /// `marks`: what held it and what is in it before it went to the other disk, now that it comes back.
    /// `isLast`: what it is copied from goes afterwards, so the copy is compared and written out here too.
    func carry(_ kind: Plan.Kind, _ from: String, to goal: String, replacing old: Facts?, isLast: Bool = false, marks: [String: Marks]? = nil) throws -> String {
        let (parent, given) = Worker.split(from), (targetParent, new) = Worker.split(goal)
        let source = try Folder(parent), target = try Folder(targetParent), name = source.stored(given)
        guard let facts = try source.facts(name) else { throw Trouble.notThere }
        let isMove = kind == .cross, isCareful = isMove || isLast
        var before: UInt64 = 0, leaving: Folder?, held: [String: Marks]?
        if opensGoals { try open(target) }
        if isMove {
            if needsAdministrator(source, name, facts) { throw Trouble.notYoursToMoveAway }
            try open(source)
            if access(source.path, W_OK) != 0 { throw reason(source, name) }
            // Everything that could keep the original from being taken away is looked at before the long copying.
            held = try lookBeforeRemoving(source, name, facts)
            let own = try hand.marks(name, in: source, withTags: false, withAccess: true)
            if own.isLocked || own.acl != "" { held?[""] = own }
            // A folder that can only be read says no here too, but its owner may move it.
            if facts.kind != .link, access(source.path(name), _DELETE_OK) != 0, try loosening(source, name, facts) == nil, case let why = reason(source, name), facts.kind == .file || why != .guarded { throw why }
            leaving = try workFolder(in: source)
        }
        if isCareful { before = try hand.fingerprint(source, name) }
        let work = try workFolder(in: target)
        var plan = Plan(kind: kind, source: source.path(name), target: target.path(new), work: work.path(new), leaving: leaving?.path(name), mark: Mark(facts), old: old.map(Mark.init), sourceDisk: source.volume, targetDisk: target.volume, sourceFolder: source.number, targetFolder: target.number,
                        loosening: isCareful ? try loosening(source, name, facts) : nil, marks: held?.isEmpty == false ? held : nil)
        if let end = marks?[""] {
            let now = try hand.marks(name, in: source, withTags: false, withAccess: true)
            plan.loosening = Loosening(start: now, open: plan.loosening?.open ?? now, end: end)
        }
        course.isCareful = isCareful
        course.dropsLocks = !isCareful
        clean(in: source.path(name))
        if kind == .copy, old == nil, target.volume != journal.disk, coming[plan.target] != plan { try journal.add(.coming([plan], at: Worker.now())) }
        try item(plan, source, target) { reached in
            try hand.copy(source, name, to: work, new, course)
            // A locked item can't be put into its place, so its copy isn't locked.
            if let copied = try work.facts(new), copied.isLocked { try hand.setFlags(new, in: work, copied.flags & ~Facts.locks) }
            if isCareful {
                try hand.compare(source, name, work, new, course)
                guard try hand.fingerprint(source, name) == before else { throw Trouble.changedMeanwhile }
            }
            // The deepest first: in a locked folder nothing can be changed any more.
            for (path, mark) in (marks ?? [:]).sorted(by: { $0.key.utf8.count > $1.key.utf8.count }) where !path.isEmpty {
                let (above, child) = Worker.split(work.path(new) + path), inside = try Folder(above)
                var now = try hand.marks(child, in: inside, withTags: false, withAccess: true)
                let was = now
                (now.mode, now.isLocked, now.acl) = (mark.mode, mark.isLocked, mark.acl)
                try hand.bring(child, in: inside, from: was, to: now)
            }
            if course.hasWritten { try journal.add(.written(at: Worker.now())) }
            guard let copied = try work.facts(new) else { throw Trouble.changedMeanwhile }
            let ready = (mark: Mark(copied), print: try hand.fingerprint(work, new))
            try journal.add(.placing(ready.mark, print: ready.print))
            reached.placing = ready
            if let old {
                reached.old = old
                guard try target.facts(new) == old else { throw Trouble.changedMeanwhile }
                try hand.swap(work, new, with: target, new)
            } else { try hand.relocate(work, new, to: target, new) }
            guard isMove, let leaving else { if isCareful { try hand.writeOut(target) }; return }
            try loosen(plan, source, name)
            try take(source, name, to: leaving, name)
            // Also when the power fails now, the copy is on its disk. That can take a while, so only then a last look at the original.
            try hand.writeOut(target)
            reached.seen = [:]
            guard try hand.fingerprint(leaving, name, { reached.see($0, $1) }) == before else { throw Trouble.originalStays }
            try journal.add(.removing)
            reached.isRemoving = true
        }
        return target.path(new)
    }

    func trash(_ path: String) throws {
        let (parent, given) = Worker.split(path)
        let source = try Folder(parent), name = source.stored(given)
        guard let facts = try source.facts(name) else { throw Trouble.notThere }
        try open(source)
        let loosening = try looseningForTrash(source, name, facts)
        if facts.isLocked, loosening == nil, hand.administrator?.has(facts) != true { throw reason(source, name) }
        clean(in: source.path(name))
        try hand.check(source, name, "trash")
        let mark = Mark(facts), full = source.path(name)
        let plan = Plan(kind: .trash, source: full, mark: mark, sourceDisk: source.volume, sourceFolder: source.number, loosening: loosening?.plan)
        try journal.add(.begin(plan))
        do {
            if let loosening { try hand.bring(name, in: source, from: loosening.now, to: loosening.plan.open) }
            let place = try putInTrash(source, name), (there, new) = Worker.split(place)
            // What was saved at the last moment is in the Trash now.
            let now = (try? Folder(there))?.facts(orNil: new).map(Mark.init) ?? mark
            try journal.add(.done(try finish(plan, [.trashed(full, to: place, now)])))
        } catch let trouble as Trouble {
            let isStill = try source.facts(name) != nil, why = trouble == .noPermission && isStill ? reason(source, name) : trouble
            try journal.add(.done(try finish(plan, isStill ? [] : [.trashed(full, to: nil, mark)])))
            throw why
        }
    }
    private func finish(_ plan: Plan, _ steps: [Step]) throws -> [Step] {
        guard let loosening = plan.loosening else { return steps }
        let steps = try fasten(loosening, Places(plan: plan, find: find), steps)
        forget(steps)
        return steps
    }

    /// Whether a disk is mounted there or somewhere inside. Asks no disk, only the list of those that are there.
    static func holdsDisk(_ path: String) -> Bool {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { return false }
        // Some room for one that is mounted just now.
        var all = Array(repeating: Darwin.statfs(), count: Int(count) + 4)
        let got = getfsstat(&all, Int32(all.count * MemoryLayout<Darwin.statfs>.stride), MNT_NOWAIT)
        return all.prefix(max(0, Int(got))).contains { disk in
            let place = withUnsafeBytes(of: disk.f_mntonname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            return place == path || place.hasPrefix(path + "/")
        }
    }

    func putInTrash(_ folder: Folder, _ name: String) throws -> String {
        // It would go along, and emptying the Trash would delete what is on it.
        if Worker.holdsDisk(folder.path(name)) { throw Trouble.holdsDisk }
        if let facts = try folder.facts(name), hand.administrator?.has(facts) == true {
            let trash = try Folder(trashCan.folder(for: folder.path(name))), new = try Names.spare(name, in: trash)
            try hand.relocate(folder, name, to: trash, new)
            return trash.path(new)
        }
        if let isForeign = hand.isForeign, let facts = try folder.facts(name), isForeign(facts) { throw Trouble.noPermission }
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
    func delete(_ path: String, twin: String? = nil, print: UInt64? = nil) throws {
        let (parent, given) = Worker.split(path)
        let source = try Folder(parent), name = source.stored(given)
        guard let facts = try source.facts(name) else { throw Trouble.notThere }
        if hand.administrator?.has(facts) == true { return try deleteAsAdministrator(source, name, facts) }
        try lookBeforeRemoving(source, name, facts)
        try open(source)
        if access(source.path, W_OK) != 0 { throw reason(source, name) }
        course.name = name
        clean(in: source.path(name))
        let work = try workFolder(in: source)
        // Out of sight in one step, so that nobody meets half a folder.
        let plan = Plan(kind: .remove, source: source.path(name), target: twin ?? "", leaving: work.path(name), mark: Mark(facts), sourceDisk: source.volume, sourceFolder: source.number, loosening: try loosening(source, name, facts))
        try item(plan, source) { reached in
            try loosen(plan, source, name)
            try take(source, name, to: work, name)
            guard try Mark(facts).fits(work.facts(name)) else { throw Trouble.changedMeanwhile }
            if let print {
                reached.seen = [:]
                guard try hand.fingerprint(work, name, { reached.see($0, $1) }) == print else { throw Trouble.changedSince }
            }
            try journal.add(.removing)
            reached.isRemoving = true
        }
    }

    // MARK: Working folders

    func workFolder(in folder: Folder) throws -> Folder {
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
    func cleanWorkFolders() -> Bool {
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
                // Whether the folder is there tells how far the last item came.
                try journal.wait()
                if try folder.facts(hidden.name) != nil { try hand.removeEmpty(hidden.name, in: folder) }
            }
        } catch { return false }
        workFolders[key] = nil
        return true
    }
}
