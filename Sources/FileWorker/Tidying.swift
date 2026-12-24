import Darwin
import Foundation

/// Many names at once, folders made around files, aliases and links, and what is in the Trash.
extension Worker {
    func renameMany(_ all: [Renaming], _ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }

    /// A new folder with these in it, all one step to undo.
    func gather(_ paths: [String], _ folder: String, _ name: String, _ outcome: inout Outcome) throws {
        let target = try Folder(folder)
        outcome.places[target.path] = folder
        let new = target.path(name)
        try each([new], &outcome) { _ in
            if let trouble = Names.check(name) { throw trouble }
            try self.makeNew(new) { work, name in try self.hand.makeFolder(name, in: work) }
            return new
        }
        guard outcome.problems.isEmpty else { return }
        outcome.count = 0
        // Also when it is stopped before anything has moved, no empty folder stays.
        defer { if outcome.count == 0, (try? takeAway(new)) != nil { outcome.results = [] } }
        let inside = try Folder(new)
        try each(paths, &outcome) { path in
            let (parent, given) = Worker.split(path), stored = try Folder(parent).stored(given)
            return try self.move(path, to: inside.path(try Names.spare(stored, in: inside)), replacing: nil)
        }
    }
    /// An empty folder that was made for something that did not come.
    private func takeAway(_ path: String) throws {
        let (parent, name) = Worker.split(path)
        try hand.removeEmpty(name, in: Folder(parent))
        try journal.add(.void(path))
    }

    /// Something new at a free name. It is made out of sight and gets the name only when it is whole.
    func makeNew(_ goal: String, _ build: (Folder, String) throws -> Void) throws {
        let (parent, name) = Worker.split(goal)
        let target = try Folder(parent)
        guard try target.facts(name) == nil, let there = target.facts else { throw Trouble.taken }
        let work = try workFolder(in: target), path = target.path(name)
        let plan = Plan(kind: .make, source: path, target: path, work: work.path(name), mark: Mark(there), sourceDisk: target.volume, targetDisk: target.volume, sourceFolder: target.number, targetFolder: target.number)
        try item(plan, target, target) { reached in
            try build(work, name)
            guard let made = try work.facts(name) else { throw Trouble.notThere }
            let ready = (mark: Mark(made), print: try hand.fingerprint(work, name))
            try journal.add(.placing(ready.mark, print: ready.print))
            reached.placing = ready
            try hand.relocate(work, name, to: target, name)
        }
    }

    func link(_ paths: [String], _ folder: String, isAlias: Bool, _ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }
    func putBack(_ paths: [String], _ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }
    func emptyTrash(_ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }
}
