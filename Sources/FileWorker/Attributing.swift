import Darwin
import Foundation

/// What can be changed about an item besides its content and name.
struct Marks: Codable, Equatable {
    var mode: UInt16
    var isLocked: Bool
    /// Nil if the tags don't matter for the change; empty if there are none. As macOS writes them, so that undo gives back the very same.
    var tags: Data?
    /// The colour the Finder shows, a number from 0 to 7.
    var color: UInt8?
    /// The access list. Nil if it doesn't matter for the change; empty if there is none.
    var acl: String?

    static let lock = UInt32(UF_IMMUTABLE)
    static let tagNote = "com.apple.metadata:_kMDItemUserTags", infoNote = "com.apple.FinderInfo"

    /// Whether it is like `a` in everything that tells `a` from `b`.
    func isLike(_ a: Marks, whereNot b: Marks) -> Bool {
        (a.mode == b.mode || mode == a.mode) && (a.isLocked == b.isLocked || isLocked == a.isLocked) && (a.tags == b.tags || tags == a.tags) && (a.color == b.color || color == a.color) && (a.acl == b.acl || acl == a.acl)
    }

    /// Bits 1 to 3 in the tenth byte.
    static func color(inInfo info: Data) -> UInt8 { info.count == 32 ? info[9] >> 1 & 7 : 0 }
    static func info(_ info: Data, withColor color: UInt8) -> Data {
        var bytes = info.count == 32 ? [UInt8](info) : [UInt8](repeating: 0, count: 32)
        bytes[9] = bytes[9] & ~(7 << 1) | color << 1
        return bytes.allSatisfy { $0 == 0 } ? Data() : Data(bytes)
    }

    func with(_ change: Attributes) throws -> Marks {
        var new = self
        switch change {
        case .permissions(let allow, let deny): new.mode = (mode | allow) & ~deny
        case .lock(let isLocked): new.isLocked = isLocked
        case .tags(let add, let remove):
            func name(_ tag: String) -> Substring { tag.prefix { $0 != "\n" } }
            let before = (try? PropertyListSerialization.propertyList(from: tags ?? Data(), format: nil)) as? [String] ?? []
            var all = before.filter { tag in !remove.contains { $0 == name(tag) } }
            for tag in add { if let i = all.firstIndex(where: { name($0) == name(tag) }) { all[i] = tag } else { all.append(tag) } }
            guard all != before else { return self }
            new.tags = try all.isEmpty ? Data() : PropertyListSerialization.data(fromPropertyList: all, format: .binary, options: 0)
            // The last one that has a colour.
            new.color = all.compactMap { $0.contains("\n") ? $0.last?.wholeNumberValue : nil }.last { 1...7 ~= $0 }.map(UInt8.init) ?? 0
        }
        return new
    }
}

/// Tags, permissions and the lock of files.
extension Worker {
    func set(_ attributes: Attributes, _ paths: [String], _ outcome: inout Outcome) throws {
        course.total = Int64(paths.count)
        try each(paths, &outcome) { path in
            let (parent, given) = Worker.split(path)
            let folder = try Folder(parent), name = folder.stored(given)
            guard let facts = try folder.facts(name) else { throw Trouble.notThere }
            course.name = name
            try course.add(1)
            if facts.isLocked, attributes != .lock(false), attributes != .lock(true) { throw Trouble.locked }
            // A link has no permissions of its own.
            if case .permissions = attributes, facts.kind == .link { return path }
            let isAboutTags = if case .tags = attributes { true } else { false }
            let was = try hand.marks(name, in: folder, withTags: isAboutTags), now = try was.with(attributes)
            return now == was ? path : try setMarks(path, Mark(facts), from: was, to: now)
        }
    }

    /// Whole or not at all, as every item. What is the same in both stays, whatever it is by now.
    func setMarks(_ path: String, _ mark: Mark, from was: Marks, to now: Marks) throws -> String {
        let (parent, given) = Worker.split(path)
        let folder = try Folder(parent), name = folder.stored(given)
        guard let facts = try folder.facts(name), mark.fits(facts) else { throw Trouble.changedSince }
        // Permissions that the change is not about stay as they are at this moment.
        var (was, now) = (was, now)
        if was.mode == now.mode { (was.mode, now.mode) = (facts.mode, facts.mode) }
        try item(Plan(kind: .mark, source: folder.path(name), mark: mark, sourceDisk: folder.volume, sourceFolder: folder.number, was: was, now: now), folder) { _ in
            try bring(name, in: folder, to: now, from: was)
            guard try hand.marks(name, in: folder, withTags: now.tags != nil, withAccess: now.acl != nil).isLike(now, whereNot: was) else { throw Trouble.notKept }
        }
        return path
    }

    /// Changes only what is still as in `old`. What somebody else has changed meanwhile stays.
    private func bring(_ name: String, in folder: Folder, to goal: Marks, from old: Marks) throws {
        guard let facts = try folder.facts(name) else { throw Trouble.notThere }
        if goal.acl != nil { return try hand.bring(name, in: folder, from: old, to: goal) }
        if old.isLocked != goal.isLocked { return try hand.setFlags(name, in: folder, goal.isLocked ? facts.flags | Marks.lock : facts.flags & ~Marks.lock) }
        guard let tags = goal.tags, let color = goal.color else { if facts.mode == old.mode { try hand.setMode(name, in: folder, goal.mode) }; return }
        // The owner of a file that can only be read may still change its tags. For that moment it can be written to.
        let isLoose = facts.kind != .link && facts.mode & 0o600 != 0o600
        if isLoose { try hand.setMode(name, in: folder, facts.mode | 0o600) }
        let there = try hand.marks(name, in: folder, withTags: true)
        if there.tags == old.tags { try hand.setTags(name, in: folder, tags) }
        if there.color == old.color, color != old.color { try hand.setColor(name, in: folder, color) }
        if isLoose || facts.mode != goal.mode && facts.mode == goal.mode | 0o600 { try hand.setMode(name, in: folder, goal.mode) }
    }

    /// Done, or back to how it was.
    func settleMarks(_ places: Places) throws -> [Step] {
        let plan = places.plan
        guard let was = plan.was, let now = plan.now, let there = try places.source(), let facts = try there.facts(), plan.mark.fits(facts) else { return [] }
        // Not yet as strict again as it was.
        let isLoose = now.tags != nil && facts.kind != .link && facts.mode != now.mode && facts.mode == now.mode | 0o600
        if !isLoose, try hand.marks(there.name, in: there.folder, withTags: now.tags != nil, withAccess: now.acl != nil).isLike(now, whereNot: was) { return [.marked(there.path, plan.mark, was: was, now: now)] }
        try bring(there.name, in: there.folder, to: was, from: now)
        return []
    }
}
