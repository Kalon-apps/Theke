import Darwin
import Foundation

/// The user's own items can be kept from being moved or deleted: macOS gives the folders of Home (Music, Desktop …) an entry
/// "everyone may not delete this", the Finder can lock an item, and the folder it is in can be read-only. The owner may take all
/// three off. That is done only after the user was asked, it is noted before, and it comes back when the item is at its goal or stays.

/// An access list as macOS writes it: a first line, then "who:deny:delete" and the like, one in a line. Empty if there is none.
enum AccessList {
    /// Without the word that forbids deleting: the item itself, or what is in the folder ("delete_child"). All else stays, in its order.
    static func open(_ text: String, _ word: String = "delete") -> String {
        let lines = text.split(separator: "\n").compactMap { line -> Substring? in
            var parts = line.split(separator: ":", omittingEmptySubsequences: false)
            guard isDenial(parts), let what = parts.last?.split(separator: ","), what.contains(Substring(word)) else { return line }
            let rest = what.filter { $0 != word }
            guard !rest.isEmpty else { return nil }
            parts[parts.count - 1] = Substring(rest.joined(separator: ","))
            return Substring(parts.joined(separator: ":"))
        }
        // Only the first line is left.
        return lines.count < 2 ? "" : lines.joined(separator: "\n") + "\n"
    }
    static func isProtecting(_ text: String, _ word: String = "delete") -> Bool { open(text, word) != text }
    /// Kind, number, name, id, "deny" with its marks, and what is denied.
    private static func isDenial(_ parts: [Substring]) -> Bool { parts.count >= 6 && parts[parts.count - 2].split(separator: ",").first == "deny" }
}

/// What an item is like before it is moved, on the way, and at its goal. Written down with the plan, so that it is also right after a crash.
struct Loosening: Codable, Equatable {
    let start: Marks, open: Marks, end: Marks
}

extension Marks {
    /// Nothing keeps it from being moved.
    var loose: Marks { var m = self; m.isLocked = false; m.acl = acl.map { AccessList.open($0) }; return m }
    /// With what `b` has other than `a`.
    func changed(from a: Marks, to b: Marks) -> Marks {
        var m = self
        if a.isLocked != b.isLocked { m.isLocked = b.isLocked }
        if a.mode != b.mode { m.mode = b.mode }
        if a.acl != b.acl { m.acl = b.acl }
        return m
    }
}

extension Hand {
    /// Empty where there is none, or where the disk has no place for one.
    func accessList(_ name: String, in folder: Folder) throws -> String {
        var list: acl_t?
        do {
            let file = try openItself(name, in: folder)
            defer { close(file) }
            list = acl_get_fd_np(file, ACL_TYPE_EXTENDED)
        } catch Trouble.noPermission { list = acl_get_link_np(folder.path(name), ACL_TYPE_EXTENDED) } // One that its owner can't read has a list all the same.
        guard let list else { return "" }
        defer { acl_free(UnsafeMutableRawPointer(list)) }
        guard let text = acl_to_text(list, nil) else { throw Trouble(errno) }
        defer { acl_free(text) }
        return String(cString: text)
    }
    private func setAccessList(_ name: String, in folder: Folder, _ text: String) throws {
        try check(folder, name, "access")
        guard let list = text.isEmpty ? acl_init(1) : acl_from_text(text) else { throw Trouble(errno) }
        defer { acl_free(UnsafeMutableRawPointer(list)) }
        var result: Int32
        do {
            let file = try openItself(name, in: folder)
            defer { close(file) }
            result = acl_set_fd_np(file, list, ACL_TYPE_EXTENDED)
        } catch Trouble.noPermission { result = acl_set_link_np(folder.path(name), ACL_TYPE_EXTENDED, list) }
        guard result == 0 else { throw errno == ENOTSUP ? Trouble.notKept : Trouble(errno) }
    }
    /// Takes off that nobody may delete it. False if nothing said so.
    /// `word`: what is denied.
    func unprotect(_ name: String, in folder: Folder, _ word: String = "delete") throws -> Bool {
        let list = try accessList(name, in: folder)
        guard AccessList.isProtecting(list, word) else { return false }
        try setAccessList(name, in: folder, AccessList.open(list, word))
        return true
    }
    /// Lock, access list and mode, as far as they are still as in `old`. A locked item can't be changed, so the lock goes first and comes last.
    func bring(_ name: String, in folder: Folder, from old: Marks, to new: Marks) throws {
        guard old != new, let facts = try folder.facts(name) else { return }
        var isLocked = facts.flags & Marks.lock != 0
        let isBrief = old.isLocked && new.isLocked && isLocked && (old.acl != new.acl || old.mode != new.mode)
        if old.isLocked && !new.isLocked && isLocked || isBrief { try setFlags(name, in: folder, facts.flags & ~Marks.lock); isLocked = false }
        if let was = old.acl, let now = new.acl, was != now, try accessList(name, in: folder) == was { try setAccessList(name, in: folder, now) }
        if old.mode != new.mode, facts.mode == old.mode { try setMode(name, in: folder, new.mode) }
        if new.isLocked, !old.isLocked || isBrief, !isLocked, let facts = try folder.facts(name) { try setFlags(name, in: folder, facts.flags | Marks.lock) }
    }
}

extension Folder {
    /// Nothing can be taken out of it: it can only be read, or an entry says so.
    var isShut: Bool { let path = path; return access(path, W_OK) != 0 || access(path, _RMFILE_OK) != 0 }
}

/// Something that is open only while a change is under way: the folder that things are taken out of, or one of many that are renamed.
struct Opened: Codable, Equatable { var path: String; let mark: Mark, disk: String, was: Marks, now: Marks }

extension Worker {
    /// Whether what holds this item may be taken off: it is the user's own, and no administrator or macOS has locked it.
    private func isLoosenable(_ facts: Facts) -> Bool { isLoosening && facts.isOwn && !facts.isSealed && !facts.isAppendOnly }

    /// How an item is made movable, if the user has said yes to that. Nil if nothing holds it.
    func loosening(_ folder: Folder, _ name: String, _ facts: Facts) throws -> Loosening? {
        guard isLoosenable(facts) else { return nil }
        let marks = try hand.marks(name, in: folder, withTags: false, withAccess: true)
        return marks.loose == marks ? nil : Loosening(start: marks, open: marks.loose, end: marks)
    }
    func loosen(_ plan: Plan, _ folder: Folder, _ name: String) throws { if let l = plan.loosening { try hand.bring(name, in: folder, from: l.start, to: l.open) } }

    /// Whether macOS says that this can't be deleted because of an entry in its own access list.
    private func isProtected(_ folder: Folder, _ name: String, _ facts: Facts) -> Bool {
        // Of a link this would tell about what it leads to.
        facts.kind != .link && access(folder.path(name), _DELETE_OK) != 0 && AccessList.isProtecting((try? hand.accessList(name, in: folder)) ?? "")
    }

    /// Why it could not be taken away from its folder, as exactly as it can be said.
    func reason(_ folder: Folder, _ name: String) -> Trouble {
        guard let facts = folder.facts(orNil: name) else { return .noPermission }
        if facts.isRestricted { return .sealed }
        if facts.isLocked { return .locked }
        if facts.isOwn, isProtected(folder, name, facts) { return .protected }
        if folder.isShut { return .folderReadOnly }
        return facts.isOwn ? .guarded : .notYours
    }
    /// Takes an item out of its folder.
    func take(_ folder: Folder, _ name: String, to goal: Folder, _ new: String) throws {
        do { try hand.relocate(folder, name, to: goal, new) } catch Trouble.noPermission {
            // It can also be the goal that says no.
            let why = reason(folder, name)
            throw why == .guarded && access(goal.path, W_OK) != 0 ? Trouble.noPermission : why
        }
    }

    // MARK: Read-only folders, and many items at once

    /// Lets things be taken out of a folder of the user's own, until the change is over.
    func open(_ folder: Folder) throws {
        guard folder.isShut, let facts = folder.facts, isLoosenable(facts) else { return }
        let (above, name) = Worker.split(folder.path)
        // The folder itself is one that is never touched.
        guard hand.mayTouch(folder.path), let parent = try? Folder(above) else { throw Trouble.folderReadOnly }
        let was = try hand.marks(name, in: parent, withTags: false, withAccess: true)
        var now = was
        (now.mode, now.isLocked, now.acl) = (was.mode | 0o300, false, was.acl.map { AccessList.open($0, "delete_child") })
        try open(Spot(folder: parent, name: name), facts, was, now)
    }
    /// Lets an item be renamed, until the change is over.
    func open(_ folder: Folder, _ name: String, _ facts: Facts) throws { if let l = try loosening(folder, name, facts) { try open(Spot(folder: folder, name: name), facts, l.start, l.open) } }
    private func open(_ spot: Spot, _ facts: Facts, _ was: Marks, _ now: Marks) throws {
        let mark = Mark(facts)
        if !opened.contains(where: { $0.mark == mark && $0.was == was }) {
            let one = Opened(path: spot.path, mark: mark, disk: spot.folder.volume, was: was, now: now)
            try journal.add(.opened(one))
            opened.append(one)
        }
        try hand.bring(spot.name, in: spot.folder, from: was, to: now)
    }
    /// All of them as they were. False if a disk is away, so that the next start does it.
    func closeOpened() -> Bool {
        opened = opened.reversed().filter { one in
            do {
                if let spot = try find(one) { try hand.bring(spot.name, in: spot.folder, from: one.now, to: one.was) }
                return false
            } catch { return true }
        }.reversed()
        return opened.isEmpty
    }
    /// At its path, or by its number wherever it is now. Nil if it is gone.
    private func find(_ one: Opened) throws -> Spot? {
        func spot(_ path: String) -> Spot? {
            let (parent, name) = Worker.split(path)
            guard let folder = try? Folder(parent), one.mark.fits(folder.facts(orNil: name)) else { return nil }
            return Spot(folder: folder, name: folder.stored(name))
        }
        if let there = spot(one.path) { return there }
        guard let near = try? Folder(nearest: one.path), near.volume == one.disk else { throw Trouble.notThere }
        return near.path(ofItem: one.mark.number).flatMap(spot)
    }
    /// One that was open for its contents and then went to the Trash, or came out of it, has got there what it shall have.
    func forget(_ steps: [Step]) { for case .marked(_, let mark, let was, _) in steps where was.acl != nil { opened.removeAll { $0.mark.number == mark.number } } }
    /// Like `loosening`, for the way to the Trash: there it stays without what held it, so that it can be deleted, and undo gives it back.
    /// An item that this change has opened already gets back what it had before that.
    func looseningForTrash(_ folder: Folder, _ name: String, _ facts: Facts) throws -> (now: Marks, plan: Loosening)? {
        let held = try loosening(folder, name, facts)
        guard try held != nil || opened.contains(where: { $0.mark.number == facts.number }) else { return nil }
        let now = try held?.start ?? hand.marks(name, in: folder, withTags: false, withAccess: true)
        return (now, Loosening(start: beforeOpening(facts, now), open: now.loose, end: now.loose))
    }
    /// What the item had before this change opened it, if it did.
    func beforeOpening(_ facts: Facts, _ now: Marks) -> Marks { opened.first { $0.mark.number == facts.number }.map { now.changed(from: $0.now, to: $0.was) } ?? now }
    /// They were renamed, all or none.
    func follow(_ moves: [Moved]) { for move in moves { for i in opened.indices where opened[i].mark == move.mark { opened[i].path = move.to } } }

    // MARK: At the end of one item

    /// The end of an item that was made movable: where it was it is as before, at its goal as it shall be there.
    func fasten(_ loosening: Loosening, _ places: Places, _ steps: [Step]) throws -> [Step] {
        let mark = places.plan.mark
        if let source = try places.source(), mark.fits(try source.facts()) { try hand.bring(source.name, in: source.folder, from: loosening.open, to: loosening.start) }
        var steps = steps
        for step in steps {
            let there: String, now: Mark
            switch step {
            case .trashed(_, let to?, let mark) where places.plan.kind == .trash: (there, now) = (to, mark)
            case .moved(_, let to, let mark):
                (there, now) = (to, mark)
                if let goal = try places.target(), mark.fits(try goal.facts()) { try hand.bring(goal.name, in: goal.folder, from: loosening.open, to: loosening.end) }
            case .made:
                // The copy on another disk is held as the original was, as far as that disk can.
                if let goal = try places.target(), let was = try? hand.marks(goal.name, in: goal.folder, withTags: false, withAccess: true) {
                    var now = was
                    now.isLocked = was.isLocked || loosening.end.isLocked
                    // Back from a disk that has no permissions.
                    if loosening.start.mode != loosening.end.mode { now.mode = loosening.end.mode }
                    now.acl = loosening.end.acl ?? was.acl
                    // What it does not take is left out. The item has been moved all the same.
                    do { try hand.bring(goal.name, in: goal.folder, from: was, to: now) } catch { now.acl = was.acl; try? hand.bring(goal.name, in: goal.folder, from: was, to: now) }
                }
                continue
            default: continue
            }
            if loosening.start != loosening.end { steps.append(.marked(there, now, was: loosening.start, now: loosening.end)) }
        }
        return steps
    }

    /// What items in the Trash have lost on their way there, by their places there, as our notes say. For all at once, since that reads all notes.
    func allLost() -> Lost {
        var found: Lost = [:]
        for number in journal.numbers { for step in journal.items(number).joined() {
            switch step {
            // Whatever came there later lost nothing, unless the next step says so.
            case .trashed(_, let to?, _): found[to] = nil
            // Undo gives it another name in the Trash for a moment.
            case .moved(let from, let to, _): found[to] = Worker.split(from).folder == Worker.split(to).folder ? found[from] : nil
            case .marked(let path, let mark, let was, let now) where was.acl != nil: found[path] = (mark, now, was)
            default: break
            }
        } }
        return found
    }
    typealias Lost = [String: (mark: Mark, from: Marks, to: Marks)]
    func lost(_ path: String, _ all: Lost) -> (from: Marks, to: Marks)? {
        let (parent, given) = Worker.split(path)
        guard !all.isEmpty, let trash = try? Folder(parent), case let name = trash.stored(given), let found = all[trash.path(name)], found.mark.fits(trash.facts(orNil: name)) else { return nil }
        return (found.from, found.to)
    }

    // MARK: What to ask about

    /// The paths are the real ones, without links. Those of these items that can be moved only when something is taken off them. Reads only.
    /// `inside`: also what is in them, as far as `goOn` lets it, since that goes too when they are deleted.
    public func held(_ paths: [String], inside: Bool = false, goOn: () -> Bool = { true }) -> Held { held(paths, folders: [], inside: inside, goOn) }
    /// `folders`: where something comes back to.
    func held(_ paths: [String], folders: [String], inside: Bool = false, _ goOn: () -> Bool = { true }) -> Held {
        var all = Held(), seen: Set<String> = []
        func look(at folder: Folder) {
            guard seen.insert(folder.path).inserted, folder.isShut, errno != EROFS, let facts = folder.facts, facts.isOwn, !facts.isSealed, hand.mayTouch(folder.path) else { return }
            if facts.isLocked { all.locked.append(folder.path) } else { all.readOnly.append(folder.path) }
        }
        for path in folders { if let folder = try? Folder(path) { look(at: folder) } }
        for path in paths where hand.mayTouch(path) {
            let (parent, given) = Worker.split(path)
            guard let folder = try? Folder(parent), case let name = folder.stored(given), let facts = folder.facts(orNil: name), !facts.isSealed else { continue }
            // On a disk that can only be read a yes would help nothing.
            if access(folder.path, W_OK) != 0, errno == EROFS { continue }
            look(at: folder)
            // The way to it may lead through a link; it is asked about once.
            let path = folder.path(name)
            if facts.isOwn {
                if facts.isLocked, !facts.isAppendOnly { all.locked.append(path) }
                if isProtected(folder, name, facts) { all.protected.append(path); all.areFolders = all.areFolders && facts.kind == .folder }
            }
            guard inside, facts.kind == .folder else { continue }
            // Its own, since this may run beside a change.
            struct Found: Error {}
            do { try Hand(mayTouch: { _ in false }).walk(folder, name) { below, f in
                if !goOn() { throw Trouble.stopped }
                if !below.isEmpty, isHeld(path + below, f) { throw Found() }
            } } catch is Found { all.inside.append(path) } catch {}
        }
        return all
    }
    /// Whether one of many is locked or protected. What only lies in a read-only folder is not, since its owner may take it out.
    func isHeld(_ path: String, _ f: Facts) -> Bool {
        guard f.isOwn, !f.isSealed else { return false }
        if f.isLocked { return true }
        guard f.kind != .link, access(path, _DELETE_OK) != 0 else { return false }
        let (above, name) = Worker.split(path)
        return access(above, W_OK) == 0 || (try? Folder(above)).map { isProtected($0, name, f) } == true
    }
    func held(_ change: Change) -> Held {
        switch change {
        case .trash(let paths), .move(let paths, _), .gather(let paths, _, _), .deleteForGood(let paths), .emptyTrash(let paths): held(Worker.roots(paths))
        case .rename(let path, _): held([path])
        case .renameMany(let all): held(all.map(\.path))
        case .putBack(let all): held(all.map(\.path), folders: all.map { Worker.split($0.to).folder })
        default: Held()
        }
    }

    /// What would be asked about if the items of one folder went into another one with the same name.
    func heldInMerge(_ source: Folder, _ target: Folder) -> Held {
        let names = ((try? source.items()) ?? []).filter { $0 != ".DS_Store" }
        var all = held(names.map(source.path))
        for name in names where source.facts(orNil: name)?.kind == .folder && target.facts(orNil: name)?.kind == .folder {
            if let a = try? Folder(name, in: source), let b = try? Folder(name, in: target) { all.add(heldInMerge(a, b)) }
        }
        return all
    }

    /// Asks for what was not said yes to yet. Throws `.stopped` if the answer is no.
    func agree(_ held: Held) throws {
        let new = held.without(agreed)
        guard !new.isEmpty, let askToLoosen else { return }
        guard askToLoosen(new) else { throw Trouble.stopped }
        agreed.add(new)
        if !isLoosening { try journal.add(.loosening) }
        isLoosening = true
    }

    /// Whatever could end the removal halfway is found before it begins. What holds something deep inside is asked about here, unless it was before.
    /// Returns what is held inside, and by what.
    @discardableResult func lookBeforeRemoving(_ folder: Folder, _ name: String, _ facts: Facts) throws -> [String: Marks] {
        var held: [String: Marks] = [:]
        func note(_ path: String) {
            let (above, child) = Worker.split(folder.path(name) + path)
            if !path.isEmpty, let inside = try? Folder(above), let marks = try? hand.marks(child, in: inside, withTags: false, withAccess: true) { held[path] = marks }
        }
        try hand.walk(folder, name) { path, f in
            if f.device != facts.device { throw Trouble.holdsDisk }
            if f.isLocked {
                guard f.isOwn, !f.isSealed, try mayLoosen(folder.path(name), isInside: !path.isEmpty) else { throw Trouble.locked }
                note(path)
            }
            // A folder that can only be read says no as well, but its owner may take things out of it.
            // Of a link this would tell about what it leads to.
            guard !path.isEmpty, f.kind != .link else { return }
            let full = folder.path(name) + path
            guard access(full, _DELETE_OK) != 0, errno == EACCES || errno == EPERM else { return }
            let (above, child) = Worker.split(full)
            // Also in a locked folder: that is open when this one's turn comes.
            if f.isOwn, !f.isSealed, isProtected(try Folder(above), child, f) {
                guard try mayLoosen(folder.path(name), isInside: true) else { throw Trouble.protected }
                note(path)
            } else if !f.isLocked, access(above, W_OK) == 0 {
                // The folder it is in says that nothing may be deleted from it.
                let around = try Folder(above), (_, itself) = Worker.split(above)
                guard let its = around.facts, its.isOwn, !its.isSealed, try AccessList.isProtecting(hand.accessList(itself, in: Folder(up: around)), "delete_child") else { throw f.isOwn ? Trouble.noPermission : .notYours }
                guard try mayLoosen(folder.path(name), isInside: true) else { throw Trouble.protected }
                note(String(path.dropLast(child.count + 1)))
            }
        }
        return held
    }
    private func mayLoosen(_ path: String, isInside: Bool) throws -> Bool {
        // For undo, and after a crash, the yes was given before.
        guard isInside, askToLoosen != nil else { return isLoosening }
        try agree(Held(inside: [path]))
        return true
    }
}

/// What the user is asked about before anything is taken off. Paths, each at most once in a list.
public struct Held: Equatable, Sendable {
    /// Nobody may delete them, as macOS has it for the folders of Home.
    public var protected: [String]
    /// All of the protected ones are folders.
    public var areFolders = true
    public var locked: [String]
    /// Folders that must be written to for it.
    public var readOnly: [String]
    /// Folders with something in them that is locked or protected.
    public var inside: [String]
    public init(protected: [String] = [], locked: [String] = [], readOnly: [String] = [], inside: [String] = []) { (self.protected, self.locked, self.readOnly, self.inside) = (protected, locked, readOnly, inside) }
    public var isEmpty: Bool { protected.isEmpty && locked.isEmpty && readOnly.isEmpty && inside.isEmpty }
    mutating func add(_ other: Held) {
        areFolders = areFolders && other.areFolders
        for way in Held.ways { self[keyPath: way] += other[keyPath: way].filter { !self[keyPath: way].contains($0) } }
    }
    func without(_ other: Held) -> Held {
        var rest = self
        for way in Held.ways { let known = Set(other[keyPath: way]); rest[keyPath: way].removeAll(where: known.contains) }
        return rest
    }
    private static let ways: [WritableKeyPath<Held, [String]> & Sendable] = [\.protected, \.locked, \.readOnly, \.inside]
    /// Whether a question about these has also asked about `other`.
    public func covers(_ other: Held) -> Bool {
        other.without(self).isEmpty
    }
}
