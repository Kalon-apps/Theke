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

    /// Aliases, as the Finder makes them, or symbolic links.
    func link(_ paths: [String], _ folder: String, isAlias: Bool, _ outcome: inout Outcome) throws {
        let target = try Folder(folder)
        outcome.places[target.path] = folder
        try each(paths, &outcome) { path in
            let (parent, given) = Worker.split(path)
            let source = try Folder(parent), name = source.stored(given), original = source.path(name)
            guard try source.facts(name) != nil else { throw Trouble.notThere }
            let ending = isAlias ? " alias" : " link"
            var start = name
            while (start + ending).utf16.count > 255 { start.removeLast() }
            let new = target.path(try Names.spare(start + ending, in: target))
            let goal = self.isBelowHome(source, target) ? Worker.relative(original, from: target.path) : original
            try self.makeNew(new) { work, name in
                if isAlias { try self.hand.makeAlias(name, in: work, to: original) } else { try self.hand.makeLink(name, in: work, to: goal) }
            }
            return new
        }
    }
    /// A relative link stays right when a folder around both is moved or restored elsewhere, as happens within Home.
    /// Everywhere else the whole path stays right when the link alone is moved.
    private func isBelowHome(_ a: Folder, _ b: Folder) -> Bool {
        guard let home = try? Folder(home), a.volume == b.volume else { return false }
        let path = home.path + "/"
        return (a.path + "/").hasPrefix(path) && (b.path + "/").hasPrefix(path)
    }
    static func relative(_ path: String, from folder: String) -> String {
        let goal = path.split(separator: "/"), here = folder.split(separator: "/")
        let shared = zip(goal.dropLast(), here).prefix { $0 == $1 }.count
        return (Array(repeating: "..", count: here.count - shared) + goal.dropFirst(shared).map(String.init)).joined(separator: "/")
    }
    func putBack(_ paths: [String], _ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }
    func emptyTrash(_ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }
}

extension Hand {
    func makeLink(_ name: String, in folder: Folder, to goal: String) throws {
        try check(folder, name, "link")
        if symlinkat(goal, folder.descriptor, name) != 0 { throw Trouble(errno) }
    }
    /// An alias keeps what macOS needs to find the original again, also after it was renamed.
    func makeAlias(_ name: String, in folder: Folder, to original: String) throws {
        try check(folder, name, "alias")
        do {
            let data = try URL(fileURLWithPath: original).bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
            try URL.writeBookmarkData(data, to: URL(fileURLWithPath: folder.path(name), isDirectory: false))
        } catch let error as NSError {
            let below = error.userInfo[NSUnderlyingErrorKey] as? NSError
            throw below?.domain == NSPOSIXErrorDomain ? Trouble(Int32(below!.code)) : Trouble.noPermission
        }
    }
}
