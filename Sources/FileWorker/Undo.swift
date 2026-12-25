import Darwin
import Foundation

/// Undo and redo: the notes of a change are turned around, the last step first.
extension Worker {
    func turnAround(_ role: ChangeNote.Role, _ goOn: @escaping () -> Bool, _ tell: @escaping (Progress) -> Void) -> Outcome? {
        let found: (number: Int, note: ChangeNote, items: [(number: Int, steps: [Step])])?
        do {
            found = try withLock {
                let all = role == .undo ? journal.undo : journal.redo
                // One whose disk was pulled out in the middle may have nothing to undo. It doesn't stand in the way.
                func last() -> Int? { all.last { !passed.contains($0) && !journal.left($0).isEmpty } }
                // After the first one the last is tried again: perhaps it is possible now.
                if last() == nil { passed = [] }
                guard let number = last(), let note = journal.note(number) else { return nil }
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
        isLoosening = journal.isLoosening(found.number)
        opensGoals = true
        defer { opensGoals = false }
        do { try look(found.items.map(\.steps), goOn) } catch let problem as Refusal { return refused(problem.name, problem.trouble) } catch Trouble.stopped { return Outcome(title: found.note.title, isStopped: true) } catch { return refused("", .changedSince) }
        defer { hand.administrator = nil }
        do {
            let foreign = foreignItems(found.items.flatMap(\.steps))
            try callAdministrator(foreign, Worker.sentence(foreign))
        } catch Trouble.stopped { return Outcome(title: found.note.title, isStopped: true) } catch { let one = problem(error); return refused(one.name, one.trouble) }
        let outcome = run(ChangeNote(role: role, of: found.number, title: found.note.title, isLoosening: isLoosening ? true : nil), goOn, tell) { outcome in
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
                } catch {
                    // Names that could not all go back wait for the next start.
                    if error is Refusal, self.journal.isOpen(self.journal.number) { throw error }
                    try self.turnBack(self.journal.number)
                    if error as? Trouble == .stopped { throw error }
                    let refusal = error as? Refusal
                    outcome.problems.append(.init(name: refusal?.name ?? steps.first.map { Worker.name($0.place) } ?? "", trouble: refusal?.trouble ?? error as? Trouble ?? .other(EIO)))
                }
            }
        }
        if outcome.count == 0, !outcome.problems.isEmpty { passed.insert(found.number) }
        return outcome
    }
    /// An item that was turned around only by half gets back to where it was. If even that fails, its steps stay noted, to be turned later.
    /// After a crash it stays as it is if somebody has written into it since `date`.
    func turnBack(_ number: Int, unlessNewerThan date: Int64? = nil) throws {
        guard let steps = journal.half(number), !steps.isEmpty else { return }
        if let date {
            let newer = steps.compactMap(\.now).filter { path in
                let (parent, name) = Worker.split(path)
                var isNewer = false
                if let folder = try? Folder(parent) { try? hand.walk(folder, name) { _, f in isNewer = isNewer || f.kind == .file && f.modified > date } }
                return isNewer
            }
            if !newer.isEmpty { changed += newer.map(Worker.name); return }
        }
        // It must not be stopped as well.
        let before = course
        course = Course()
        defer { course = before }
        if (try? turn(steps)) != nil { try journal.add(.back) }
    }
    /// What there is to do for the steps of one item: what comes back from another disk is copied and compared.
    func size(_ steps: [Step]) -> Int64 {
        var size: Int64 = 1
        for case .removed(_, let twin?, _) in steps {
            let (parent, name) = Worker.split(twin)
            if let folder = try? Folder(parent) { try? hand.walk(folder, name) { _, f in size += ((f.kind == .file ? f.size : 0) + 1) * 2 } }
        }
        return size
    }
    struct Refusal: Error { let name: String, trouble: Trouble }

    /// Before anything is undone: is everything still as it was left, and are the old places free?
    private func look(_ items: [[Step]], _ goOn: () -> Bool) throws {
        func facts(_ path: String) throws -> Facts? {
            let (folder, name) = Worker.split(path)
            do { return try Folder(folder).facts(name) } catch Trouble.notThere { return nil }
        }
        enum Expected { case print(UInt64), mark(Mark), marks(Mark, was: Marks, now: Marks) }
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
        // Many renamings in one are looked at one by one.
        var all: [Step] = [], asides: Set<String> = []
        for step in items.joined() {
            switch step {
            case .renamed(let moves): all += moves.map { .moved($0.from, $0.to, $0.mark) }
            // Put Back with Replace: the two have changed places.
            case .moved(let from, let to, let mark) where Worker.isExchange(all.last, step):
                let aside = from + "/", old = all.removeLast()
                asides.insert(aside)
                all += [.moved(from, aside, mark), old, .moved(aside, to, mark)]
            default: all.append(step)
            }
        }
        /// What each path was left by, for names whose upper and lower case alone were changed.
        var movedFrom: [String: [Mark]] = [:]
        for case .moved(let from, _, let mark) in all { movedFrom[from, default: []].append(mark) }
        for step in all {
            guard goOn() else { throw Trouble.stopped }
            into(step.place)
            switch step {
            case .made(let path, let print, _): left.remove(path); add(path, .print(print))
            case .moved(let from, let to, let mark): go(from, to); into(to); left.remove(to); add(to, .mark(mark))
            case .trashed(let from, let to, let mark):
                guard let to else { throw Refusal(name: Worker.name(from), trouble: .notThere) }
                do { _ = try facts(to) } catch Trouble.noPermission { throw Refusal(name: Worker.name(from), trouble: .trashClosed) }
                go(from, to); add(to, .mark(mark))
            case .removed(let path, let twin, _):
                guard twin != nil else { throw Refusal(name: Worker.name(path), trouble: .notThere) }
                go(path, nil)
            case .marked(let path, let mark, let was, let now): add(path, .marks(mark, was: was, now: now))
            case .partGone(let path): throw Refusal(name: Worker.name(path), trouble: .partGone)
            case .renamed: break
            }
        }
        left.subtract(asides)
        var writable: [String: Bool] = [:]
        func mayWrite(_ folder: String) -> Bool {
            if let known = writable[folder] { return known }
            let may = access(folder, W_OK) == 0 || isLoosening && (try? Folder(folder).facts).map { $0.isOwn && !$0.isSealed } == true
                || administrator?.helper != nil && Worker.isForAdministrator(folder + "/x", home: home) && (try? Folder(folder).facts).map { !$0.isOwn } == true
            writable[folder] = may
            return may
        }
        for (path, expected) in here {
            guard goOn() else { throw Trouble.stopped }
            guard let now = try facts(path) else { throw Refusal(name: Worker.name(path), trouble: .notThere) }
            let (folder, name) = Worker.split(path), isAsLeft: Bool
            switch expected {
            case .print(let print): isAsLeft = try hand.fingerprint(Folder(folder), name) == print
            case .mark(let mark): isAsLeft = mark.fits(now)
            case .marks(let mark, let was, let left):
                guard mark.fits(now), try hand.marks(name, in: Folder(folder), withTags: left.tags != nil, withAccess: left.acl != nil).isLike(left, whereNot: was) else { throw Refusal(name: name, trouble: .changedSince) }
                if now.isLocked, was.isLocked == left.isLocked { throw Refusal(name: name, trouble: .locked) }
                continue
            }
            guard isAsLeft else { throw Refusal(name: name, trouble: .changedSince) }
            if now.isLocked, now.isSealed || !(now.isOwn ? isLoosening : administrator?.helper != nil) { throw Refusal(name: name, trouble: .locked) }
            guard mayWrite(folder) else { throw Refusal(name: name, trouble: .noPermission) }
        }
        // The folders that something comes back to, unless they come back themselves.
        var seen: Set<String> = []
        for path in left where here[path] == nil {
            let (folder, name) = Worker.split(path)
            guard seen.insert(folder).inserted else { continue }
            var up = folder, comesBack = false
            while up.count > 1, !comesBack { comesBack = left.contains(up); up = (up as NSString).deletingLastPathComponent }
            guard !comesBack else { continue }
            guard let there = try? Folder(folder) else { throw Refusal(name: name, trouble: .folderGone) }
            guard mayWrite(there.path) else { throw Refusal(name: name, trouble: .noPermission) }
        }
        for path in left where here[path] == nil {
            guard let now = try facts(path) else { continue }
            // Only upper and lower case were changed: the item itself answers to its old name.
            // Or another one has taken that name in the other case, and leaves it before.
            let isItself = movedFrom[path]?.contains { $0.fits(now) } == true || here.contains { other, expected in
                if case .mark(let mark) = expected { return other.compare(path, options: .caseInsensitive) == .orderedSame && mark.fits(now) }
                return false
            }
            if !isItself { throw Refusal(name: Worker.name(path), trouble: .taken) }
        }
    }

    private func isEmpty(_ path: String) throws -> Bool {
        let (parent, name) = Worker.split(path), folder = try Folder(parent)
        guard let facts = try folder.facts(name) else { return false }
        return switch facts.kind { case .file: facts.size == 0; case .folder: try Folder(name, in: folder).names().isEmpty; case .link: true; case .special: false }
    }
    /// The replaced item went to the Trash under the name that the other one had there.
    private static func isExchange(_ step: Step?, _ next: Step) -> Bool {
        if case .trashed(let goal, let place?, _)? = step, case .moved(place, goal, _) = next { return true }
        return false
    }
    /// Turns the steps of one item around, the last one first. Returns what is there again.
    private func turn(_ steps: [Step]) throws -> [String] {
        var results: [String] = []
        var steps = steps
        /// One that was moved goes back. If the two have changed places, one of them goes aside for that.
        func back(_ step: Step, _ from: String, _ to: String, _ changing: (from: Marks, to: Marks)? = nil) throws {
            guard Worker.isExchange(steps.last, step) else { return results.append(try move(to, to: from, replacing: nil, changing: changing)) }
            steps.removeLast()
            let (parent, name) = Worker.split(from), trash = try Folder(parent)
            let aside = trash.path(try Names.free(name, in: trash, isFolder: false, isCopy: false))
            _ = try move(to, to: aside, replacing: nil, changing: changing)
            results.append(try move(from, to: to, replacing: nil))
            _ = try move(aside, to: from, replacing: nil)
        }
        while let step = steps.popLast() {
            // What was taken off on the way comes back on the way, in one item: there is no moment in which only the half is done.
            if case .marked(let there, _, let was, let now) = step, was.acl != nil, let last = steps.last {
                switch last {
                case .trashed(let from, there, _), .moved(let from, there, _): steps.removeLast(); try back(last, from, there, (now, was)); continue
                default: break
                }
            }
            switch step {
            case .made(let path, let print, let twin):
                let (parent, made) = Worker.split(path)
                guard try hand.fingerprint(Folder(parent), made) == print else { throw Trouble.changedSince }
                do { try trash(path) } catch Trouble.noTrash {
                    // No Trash on this disk. What is new and still empty may go; there is nothing in it to lose.
                    if try twin == nil && isEmpty(path) { try delete(path, print: print); continue }
                    // If the original is there and the same, the copy may go.
                    guard let twin else { throw Trouble.noTrash }
                    let (a, name) = Worker.split(twin), (b, other) = Worker.split(path)
                    try hand.compare(try Folder(a), name, try Folder(b), other, Course(), isExact: true)
                    try delete(path, twin: twin, print: print)
                }
            case .moved(let from, let to, _): try back(step, from, to)
            case .trashed(let from, let to, _):
                guard let to else { throw Trouble.notThere }
                results.append(try move(to, to: from, replacing: nil))
            case .removed(let path, let twin, let marks):
                guard let twin else { throw Trouble.notThere }
                results.append(try carry(.copy, twin, to: path, replacing: nil, isLast: true, marks: marks))
            case .marked(let path, let mark, let was, let now): results.append(try setMarks(path, mark, from: now, to: was))
            case .partGone: throw Trouble.partGone
            case .renamed(let moves): results += try renameAll(moves.reversed().map { Moved(from: $0.to, to: $0.from, mark: $0.mark) })
            }
        }
        return results
    }
}
