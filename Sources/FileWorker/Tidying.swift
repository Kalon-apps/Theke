import Darwin
import Foundation

/// Many names at once, folders made around files, aliases and links, and what is in the Trash.
extension Worker {
    /// All of them or none; names may change places. One step, so that it is undone as a whole, and after a crash
    /// taken back as a whole.
    func renameMany(_ all: [Renaming], _ outcome: inout Outcome) throws {
        let todo = renamings(all, &outcome)
        guard outcome.problems.isEmpty, !todo.isEmpty else { return }
        let wanted = Set(todo.map { Worker.key($0.folder, $0.new) })
        var first: [Moved] = [], then: [Moved] = []
        for one in todo {
            var from = one.folder.path(one.name)
            // Whoever has a name that one of them wants steps aside first.
            if wanted.contains(Worker.key(one.folder, one.name)) {
                let aside = one.folder.path(mark + "aside-" + String(UInt32.random(in: 0 ... .max), radix: 36))
                first.append(Moved(from: from, to: aside, mark: one.mark))
                from = aside
            }
            then.append(Moved(from: from, to: one.folder.path(one.new), mark: one.mark))
        }
        do {
            outcome.results = try renameAll(first + then)
            outcome.count = todo.count
        } catch let problem as Refusal {
            outcome.problems.append(.init(name: problem.name, trouble: problem.trouble))
        }
    }

    /// Does the renamings in their order. They are noted once before the first and once after the last, which is quick also
    /// for many. If one fails, those before it are taken back. Returns where the items are now.
    func renameAll(_ moves: [Moved]) throws -> [String] {
        hand.onHolding = { [journal] in try journal.add(.holding($0, from: $1)) }
        defer { hand.onHolding = nil }
        var folders: [String: Folder] = [:]
        func folder(_ path: String) throws -> Folder {
            if let known = folders[path] { return known }
            let folder = try Folder(path)
            folders[path] = folder
            return folder
        }
        // One that is renamed here as well is not there yet under that path.
        let places = Set(moves.flatMap { [Worker.split($0.from).folder, Worker.split($0.to).folder] }).compactMap { path in (try? Folder(path)).map { Place(path: path, number: $0.number, disk: $0.volume) } }
        if isLoosening {
            var seen: Set<UInt64> = []
            for (i, move) in moves.enumerated() where seen.insert(move.mark.number).inserted {
                // Where it is now: its path is right only when those before it have got their new names.
                var now = move.from
                for before in moves[..<i].reversed() { if now == before.to { now = before.from } else if now.hasPrefix(before.to + "/") { now = before.from + now.dropFirst(before.to.count) } }
                let (parent, name) = Worker.split(now)
                guard let there = try? Folder(parent) else { continue }
                try open(there)
                if let facts = there.facts(orNil: name) { try open(there, name, facts) }
            }
        }
        try journal.add(.renaming(moves, in: places))
        course.total += Int64(moves.count)
        var done = 0
        do {
            for move in moves {
                course.name = Worker.name(move.from)
                try course.add(1)
                let (from, name) = Worker.split(move.from), (to, new) = Worker.split(move.to)
                // Saved anew by another program in the meantime, it is another file, and the way back would not know it.
                guard move.mark.fits(try folder(from).facts(name)) else { throw Trouble.changedMeanwhile }
                try take(folder(from), name, to: folder(to), new)
                done += 1
            }
        } catch let trouble as Trouble {
            // Named as the user knows it.
            let failed = moves[done], original = moves.prefix(done).first { $0.to == failed.from }?.from ?? failed.from
            let isGone = folders.values.contains { $0.facts == nil }
            // If some can't go back now, the note stays open and the next start tries again.
            guard (try? takeBack(moves, places, notes: (0..<done).map { (moves[$0].to, moves[$0].from) })) != nil else { throw Refusal(name: Worker.name(original), trouble: isGone ? .diskGone : trouble) }
            try journal.add(.done([]))
            if trouble == .stopped { throw trouble }
            throw Refusal(name: Worker.name(original), trouble: trouble)
        }
        try journal.add(.done([.renamed(moves)]))
        follow(moves)
        let targets = Set(moves.map(\.from))
        return moves.map(\.to).filter { !targets.contains($0) || !Worker.name($0).hasPrefix(mark) }
    }

    /// After a crash, or when the disk is there again: renamings that were not all made are taken back.
    func takeBackRenaming(_ lines: [Line]) throws {
        guard let start = lines.lastIndex(where: { if case .renaming = $0 { return true }; return false }), case .renaming(let moves, let places) = lines[start],
              !lines[start...].contains(where: { if case .done = $0 { return true }; return false }) else { return }
        let holdings = lines[start...].compactMap { line -> (path: String, from: String)? in if case .holding(let path, let from) = line { return (path, from) }; return nil }
        hand.onHolding = { [journal] in try journal.add(.holding($0, from: $1)) }
        defer { hand.onHolding = nil }
        try takeBack(moves, places, notes: holdings.isEmpty ? nil : holdings, isLastSure: false)
        try journal.add(.done([]))
    }

    /// The last one first. All that can go back do, also if one can't.
    /// `notes`: the renamings that were begun, one way or the other. Only the last one may not have been made, and then an empty item may
    /// still hold its name. Disks that need that can't tell two empty files from each other. Without notes, what stands under the names tells
    /// which were made.
    private func takeBack(_ moves: [Moved], _ places: [Place], notes: [(path: String, from: String)]?, isLastSure: Bool = true) throws {
        var open: [String: Folder?] = [:]
        /// Each name leads to one renaming, from it and to it.
        let to = Dictionary(moves.enumerated().map { ($1.to, $0) }) { $1 }, from = Dictionary(moves.enumerated().map { ($1.from, $0) }) { $1 }
        /// A folder that is renamed here as well is known by its number.
        func place(_ path: String) -> Place? {
            if let known = places.first(where: { $0.path == path }) { return known }
            guard path.count > 1, let i = to[path] ?? from[path], let above = place(Worker.split(path).folder) else { return nil }
            return Place(path: path, number: moves[i].mark.number, disk: above.disk)
        }
        func spot(_ path: String) throws -> Spot? {
            let (parent, name) = Worker.split(path)
            if let known = open[parent] { return known.map { Spot(folder: $0, name: name) } }
            let folder = try place(parent).flatMap { try find($0.path, $0.number, $0.disk) }
            open[parent] = folder
            return folder.map { Spot(folder: $0, name: name) }
        }
        func stands(_ path: String, _ mark: Mark) throws -> Bool { mark.fits(try spot(path)?.facts()) }
        /// By their new names.
        var made: Set<String>?
        if let notes {
            made = []
            for (i, note) in notes.enumerated() {
                let isForth = to[note.path].map { moves[$0].from == note.from } == true
                if !isLastSure, i == notes.count - 1, let mark = (from[note.from] ?? to[note.from]).map({ moves[$0].mark }), try stands(note.from, mark) {
                    if let held = try spot(note.path) { try hand.removeHolder(held.name, in: held.folder) }
                } else if isForth { made!.insert(note.path) } else { made!.remove(note.from) }
            }
        }
        func isMade(_ move: Moved) throws -> Bool {
            if let made { return made.contains(move.to) }
            // It may be at its place still, or have come back there.
            for path in [move.from] + (to[move.from].map { [moves[$0].from] } ?? []) {
                guard let old = try spot(path), let here = try old.facts(), move.mark.fits(here) else { continue }
                // Where only the spelling differs, both names lead to one item.
                let new = Worker.name(move.to), isRespelled = Worker.split(path).folder == Worker.split(move.to).folder && !old.name.utf8.elementsEqual(new.utf8) && old.folder.stored(old.name).utf8.elementsEqual(new.utf8)
                if !isRespelled { return false }
            }
            return true
        }
        var late: Error?
        for move in moves.reversed() {
            do {
                guard let new = try spot(move.to), let old = try spot(move.from), let there = try new.facts() else { continue }
                // Under one of our hidden names nothing stays, whoever wrote it.
                guard try Worker.name(move.to).hasPrefix(mark) || move.mark.fits(there) && isMade(move) else { continue }
                do { try hand.relocate(new.folder, new.name, to: old.folder, old.name) } catch Trouble.taken {
                    // Something new has the old name. It must not stay under a hidden one.
                    try hand.relocate(new.folder, new.name, to: old.folder, try Names.spare(old.name, in: old.folder))
                }
            } catch { late = late ?? error }
        }
        if let late { throw late }
    }

    private typealias Renamed = (folder: Folder, name: String, new: String, mark: Mark)
    /// Looks at all of them before the first one is touched. The deepest come first, so that no path changes under another.
    private func renamings(_ all: [Renaming], _ outcome: inout Outcome) -> [Renamed] {
        var todo: [Renamed] = [], folders: [String: Folder] = [:]
        let depth = all.map { $0.path.utf8.reduce(0) { $1 == 47 ? $0 + 1 : $0 } }
        for i in all.indices.sorted(by: { (depth[$1], $0) < (depth[$0], $1) }) {
            let (parent, given) = Worker.split(all[i].path), new = all[i].name
            do {
                let folder = try folders[parent] ?? Folder(parent)
                folders[parent] = folder
                outcome.places[folder.path] = parent
                let name = folder.stored(given)
                guard let facts = try folder.facts(name) else { throw Trouble.notThere }
                if name.utf8.elementsEqual(new.utf8) { continue }
                if facts.isLocked, hand.administrator?.has(facts) != true, try loosening(folder, name, facts) == nil { throw reason(folder, name) }
                if let trouble = Names.check(new, was: name) { throw trouble }
                todo.append((folder, name, new, Mark(facts)))
            } catch { outcome.problems.append(.init(name: given, trouble: (error as? Trouble) ?? .other(EIO))) }
        }
        // Nobody else may have a new name, and no two the same.
        let leaving = Set(todo.map { Worker.key($0.folder, $0.name) })
        var given: Set<String> = []
        for one in todo {
            let key = Worker.key(one.folder, one.new)
            if !given.insert(key).inserted || !leaving.contains(key) && one.folder.facts(orNil: one.new) != nil { outcome.problems.append(.init(name: one.name, trouble: .taken)) }
        }
        return todo
    }
    /// Two names with the same key are one name to the disk of that folder.
    private static func key(_ folder: Folder, _ name: String) -> String {
        let name = name.precomposedStringWithCanonicalMapping
        return folder.path + "/" + (folder.can(0, VOL_CAP_FMT_CASE_SENSITIVE) ? name : name.lowercased())
    }

    /// A new folder with these in it, all one step to undo.
    func gather(_ paths: [String], _ folder: String, _ name: String, _ outcome: inout Outcome) throws {
        let target = try Folder(folder)
        outcome.places[target.path] = folder
        let new = target.path(name)
        // Things in a read-only folder go into a new one in it.
        if isLoosening, paths.contains(where: { (try? Folder(Worker.split($0).folder))?.number == target.number }) { try open(target) }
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

    // MARK: The Trash

    /// Out of the Trash, each to where it was, as a move: nothing is written over without asking.
    func putBack(_ all: [PutBack], _ answers: inout Answers, _ outcome: inout Outcome) throws {
        var made: [String] = []
        let losses = allLost()
        // A folder that was made again for something that then stayed in the Trash does not stay.
        defer { if !made.isEmpty, cleanWorkFolders() { made.reversed().forEach { try? takeAway($0) } } }
        for (i, one) in all.enumerated() {
            answers.toCome = all.count - 1 - i
            let (from, name) = Worker.split(one.path), (folder, old) = Worker.split(one.to)
            do {
                guard Trash.holds(from, home: home) else { throw Trouble.forbidden }
                var missing: [String] = [], up = folder
                while up != "/", (try? Folder(up)) == nil { missing.append(up); up = Worker.split(up).folder }
                guard missing.isEmpty || one.makesFolder else { throw Trouble.folderGone }
                for path in missing.reversed() {
                    try makeNew(path) { work, name in try hand.makeFolder(name, in: work) }
                    made.append(path)
                }
                let target = try Folder(folder)
                outcome.places[target.path] = folder
                returning = lost(one.path, losses)
                opensGoals = true
                defer { returning = nil; opensGoals = false }
                try bring(one.path, target, isCopy: false, as: old, &answers, &outcome)
            } catch Trouble.stopped { throw Trouble.stopped } catch let trouble as Trouble { outcome.problems.append(.init(name: name, trouble: trouble)) }
        }
    }

    /// Deletes for good what is named, and only out of a Trash.
    func emptyTrash(_ paths: [String], _ outcome: inout Outcome) throws {
        var there: [String] = []
        for path in paths {
            let (folder, name) = Worker.split(path)
            guard Trash.holds(folder, home: home) else { outcome.problems.append(.init(name: name, trouble: .forbidden)); continue }
            // What has gone meanwhile is no problem.
            if let real = try? Folder(folder), (try? real.facts(real.stored(name))) != nil { there.append(path) }
        }
        try deleteAll(there, &outcome, title: Worker.title(.emptyTrash(paths)))
    }

    /// What lies in these Trash folders now. Links are counted and not followed. Reads only.
    public func trashContents(_ folders: [String]) -> Trash.Contents {
        var all = Trash.Contents()
        // Its own, since this may run beside a change.
        let reader = Hand(mayTouch: { _ in false })
        for path in folders {
            do {
                let folder = try Folder(path)
                for name in try folder.items().sorted() where name != ".DS_Store" && !name.hasPrefix(mark) {
                    all.paths.append(folder.path(name))
                    let path = folder.path(name)
                    try? reader.walk(folder, name) { below, f in
                        all.size += f.kind == .file ? f.size : 0
                        guard isHeld(path + below, f) else { return }
                        if !below.isEmpty { if all.held.inside.last != path { all.held.inside.append(path) } } else if f.isAppendOnly {} else if f.isLocked { all.held.locked.append(path) } else { all.held.protected.append(path) }
                    }
                }
            } catch Trouble.noPermission { all.closed.append(path) } catch {}
        }
        return all
    }

    /// Where these items of a Trash were: as the notes of our own changes say, or else the Finder's. Reads only.
    public func origins(_ paths: [String]) -> [String: String] {
        var found: [String: String] = [:], resolved: [String: [(path: String, facts: Facts)]] = [:], folders: [String: [String]] = [:]
        for path in paths {
            let (parent, name) = Worker.split(path)
            guard let folder = try? Folder(parent), let facts = try? folder.facts(folder.stored(name)) else { continue }
            resolved[folder.path(folder.stored(name)), default: []].append((path, facts))
            folders[parent, default: []].append(name)
        }
        // A later note is nearer to the truth.
        for number in journal.numbers {
            for case .trashed(let from, let to?, let mark) in journal.items(number).joined() {
                for item in resolved[to] ?? [] where mark.fits(item.facts) { found[item.path] = from }
            }
        }
        // Thrown away once more by redo, and the first note is gone.
        for number in journal.numbers {
            for case .moved(let from, let to, let mark) in journal.items(number).joined() {
                for item in resolved[to] ?? [] where found[item.path] == nil && mark.fits(item.facts) { found[item.path] = from }
            }
        }
        for (parent, names) in folders where Trash.holds(parent, home: home) {
            let notes = Trash.notes(in: parent)
            for name in names where found[Worker.join(parent, name)] == nil {
                // What was replaced went to the Trash out of a hidden folder beside its place.
                found[Worker.join(parent, name)] = notes[name].map { place in
                    let (folder, old) = Worker.split(place), (above, last) = Worker.split(folder)
                    return last.hasPrefix(mark) ? Worker.join(above, old) : place
                }
            }
        }
        return found
    }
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
