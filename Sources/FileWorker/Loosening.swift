import Darwin
import Foundation

/// The user's own items can be kept from being moved or deleted: macOS gives the folders of Home (Music, Desktop …) an entry
/// "everyone may not delete this", and the Finder can lock an item. The owner may take both off. That is done only after the user
/// was asked, it is noted before, and what doesn't go to the Trash gets it back.

/// An access list as macOS writes it: a first line, then "who:deny:delete" and the like, one in a line. Empty if there is none.
enum AccessList {
    /// Without the word that forbids deleting. All else stays, in its order.
    static func open(_ text: String) -> String {
        let lines = text.split(separator: "\n").compactMap { line -> Substring? in
            var parts = line.split(separator: ":", omittingEmptySubsequences: false)
            guard isDenial(parts), let what = parts.last?.split(separator: ","), what.contains("delete") else { return line }
            let rest = what.filter { $0 != "delete" }
            guard !rest.isEmpty else { return nil }
            parts[parts.count - 1] = Substring(rest.joined(separator: ","))
            return Substring(parts.joined(separator: ":"))
        }
        // Only the first line is left.
        return lines.count < 2 ? "" : lines.joined(separator: "\n") + "\n"
    }
    static func isProtecting(_ text: String) -> Bool { open(text) != text }
    /// Kind, number, name, id, "deny" with its marks, and what is denied.
    private static func isDenial(_ parts: [Substring]) -> Bool { parts.count >= 6 && parts[parts.count - 2].split(separator: ",").first == "deny" }
}

/// What an item is like before it is moved, on the way, and at its goal. Written down with the plan, so that it is also right after a crash.
struct Loosening: Codable, Equatable {
    let start: Marks, open: Marks, end: Marks
}

extension Marks {
    /// Nothing keeps it from being moved.
    var loose: Marks { var m = self; m.isLocked = false; m.acl = acl.map(AccessList.open); return m }
    /// With what `b` has other than `a`.
    func changed(from a: Marks, to b: Marks) -> Marks {
        var m = self
        if a.isLocked != b.isLocked { m.isLocked = b.isLocked }
        if a.acl != b.acl { m.acl = b.acl }
        return m
    }
}

extension Hand {
    /// Empty where there is none, or where the disk has no place for one.
    func accessList(_ name: String, in folder: Folder) throws -> String {
        let file = try openItself(name, in: folder)
        defer { close(file) }
        guard let list = acl_get_fd_np(file, ACL_TYPE_EXTENDED) else { return "" }
        defer { acl_free(UnsafeMutableRawPointer(list)) }
        guard let text = acl_to_text(list, nil) else { throw Trouble(errno) }
        defer { acl_free(text) }
        return String(cString: text)
    }
    private func setAccessList(_ name: String, in folder: Folder, _ text: String) throws {
        try check(folder, name, "access")
        guard let list = text.isEmpty ? acl_init(1) : acl_from_text(text) else { throw Trouble(errno) }
        defer { acl_free(UnsafeMutableRawPointer(list)) }
        let file = try openItself(name, in: folder)
        defer { close(file) }
        guard acl_set_fd_np(file, list, ACL_TYPE_EXTENDED) == 0 else { throw errno == ENOTSUP ? Trouble.notKept : Trouble(errno) }
    }
    /// Lock, access list and mode, as far as they are still as in `old`. A locked item can't be changed, so the lock goes first and comes last.
    func bring(_ name: String, in folder: Folder, from old: Marks, to new: Marks) throws {
        guard old != new, let facts = try folder.facts(name) else { return }
        var isLocked = facts.flags & Marks.lock != 0
        if old.isLocked, !new.isLocked, isLocked { try setFlags(name, in: folder, facts.flags & ~Marks.lock); isLocked = false }
        if let was = old.acl, let now = new.acl, was != now, try accessList(name, in: folder) == was { try setAccessList(name, in: folder, now) }
        if old.mode != new.mode, facts.mode == old.mode { try setMode(name, in: folder, new.mode) }
        if new.isLocked, !old.isLocked, !isLocked, let facts = try folder.facts(name) { try setFlags(name, in: folder, facts.flags | Marks.lock) }
    }
}

extension Worker {
    /// How an item of the user's own is made movable, if the user has said yes to that. Nil if nothing holds it.
    func loosening(_ folder: Folder, _ name: String, _ facts: Facts) throws -> Loosening? {
        guard isLoosening, facts.isOwn else { return nil }
        let marks = try hand.marks(name, in: folder, withTags: false, withAccess: true)
        return marks.loose == marks ? nil : Loosening(start: marks, open: marks.loose, end: marks)
    }

    /// Why it could not be taken away from its folder, as exactly as it can be said.
    func reason(_ folder: Folder, _ name: String) -> Trouble {
        guard let facts = folder.facts(orNil: name) else { return .noPermission }
        if facts.isLocked { return .locked }
        if facts.isOwn, let list = try? hand.accessList(name, in: folder), AccessList.isProtecting(list) { return .protected }
        if access(folder.path, W_OK) != 0 { return .folderReadOnly }
        return facts.isOwn ? .noPermission : .notYours
    }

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
            default: continue
            }
            if loosening.start != loosening.end { steps.append(.marked(there, now, was: loosening.start, now: loosening.end)) }
        }
        return steps
    }

    /// What an item in the Trash has lost on its way there, as our notes say.
    func lost(_ path: String) -> (from: Marks, to: Marks)? {
        let (parent, given) = Worker.split(path)
        guard let trash = try? Folder(parent), case let name = trash.stored(given), let facts = trash.facts(orNil: name), case let path = trash.path(name) else { return nil }
        var found: (from: Marks, to: Marks)?
        for number in journal.numbers { for steps in journal.items(number) { for case .marked(path, let mark, let was, let now) in steps where was.acl != nil && mark.fits(facts) { found = (now, was) } } }
        return found
    }

    /// Those of these items that can be moved only when something is taken off them. Reads only.
    public func held(_ paths: [String]) -> Held {
        var all = Held()
        for path in paths where hand.mayTouch(path) {
            let (parent, given) = Worker.split(path)
            guard let folder = try? Folder(parent), case let name = folder.stored(given), let facts = folder.facts(orNil: name), facts.isOwn else { continue }
            // Of a link this would tell about what it leads to.
            if facts.kind != .link, access(folder.path(name), _DELETE_OK) != 0, let list = try? hand.accessList(name, in: folder), AccessList.isProtecting(list) { all.protected.append(path); all.areFolders = all.areFolders && facts.kind == .folder }
        }
        return all
    }
}

/// What the user is asked about before anything is taken off.
public struct Held: Equatable, Sendable {
    /// macOS, or somebody else, has said that nobody may delete them.
    public var protected: [String] = []
    /// All of the protected ones are folders.
    public var areFolders = true
    public init(protected: [String] = []) { self.protected = protected }
    public var isEmpty: Bool { protected.isEmpty }
    /// Whether a question about these has also asked about `other`.
    public func covers(_ other: Held) -> Bool { Set(other.protected).isSubset(of: protected) }
}
