import Darwin
import Foundation

/// Bringing one item into a whole state: after it was done, after it failed, and after a crash.
extension Worker {
    /// How far one item had come.
    struct Reached {
        var placing: (mark: Mark, print: UInt64)?
        /// Of something built.
        var name: String?
        var isRemoving = false
        /// By the administrator.
        var removed = 0
        var holding: (path: String, from: String)?
        /// Size and date of all files at the last look at what is to be removed. Anything newer must not go. Not known after a crash.
        var seen: [String: (size: Int64, modified: Int64)]?
        mutating func see(_ path: String, _ facts: Facts) { if facts.kind == .file { seen?[path] = (facts.size, facts.modified) } }
        /// What the user was asked about, with its size and date. Not known after a crash.
        var old: Facts?
    }

    /// One name in an open folder.
    struct Spot {
        let folder: Folder, name: String
        func facts() throws -> Facts? { try folder.facts(name) }
        var path: String { folder.path(name) }
    }
    /// The four places of a plan, as far as they are there. Each is opened only when it is needed, since one of the two disks may be away.
    struct Places {
        let plan: Plan
        let find: (String, UInt64, String) throws -> Folder?
        private func open(_ path: String, _ number: UInt64, _ disk: String) throws -> Spot? { try find(Worker.split(path).folder, number, disk).map { Spot(folder: $0, name: Worker.name(path)) } }
        /// In the hidden folder beside it.
        private func within(_ parent: Spot?, _ path: String) throws -> Spot? {
            guard let parent else { return nil }
            let (folder, name) = Worker.split(path)
            do { return Spot(folder: try Folder(Worker.name(folder), in: parent.folder), name: name) } catch Trouble.notThere { return nil }
        }
        func source() throws -> Spot? { try open(plan.source, plan.sourceFolder, plan.sourceDisk) }
        func target() throws -> Spot? { plan.target.isEmpty || plan.kind == .remove ? nil : try open(plan.target, plan.targetFolder, plan.targetDisk) }
        func work() throws -> Spot? { try plan.work.flatMap { try within(target(), $0) } }
        func leaving() throws -> Spot? { try plan.leaving.flatMap { try within(source(), $0) } }
        /// The paths as they are now, for the notes.
        func sourcePath() throws -> String { try source()?.path ?? plan.source }
        func targetPath() throws -> String { try target()?.path ?? plan.target }
    }

    /// Looks at the disk, brings one item into a whole state and tells what has been done in the end.
    /// Once an item is in its place it is finished; before that it is taken back.
    /// `late` tells what went wrong although the item is in order.
    func settle(_ plan: Plan, _ reached: Reached, isAfterCrash: Bool, late: inout Trouble?) throws -> [Step] {
        let places = Places(plan: plan, find: find)
        let steps = try settle(places, reached, isAfterCrash: isAfterCrash, late: &late)
        return try plan.loosening.map { try fasten($0, places, steps) } ?? steps
    }
    private func settle(_ places: Places, _ reached: Reached, isAfterCrash: Bool, late: inout Trouble?) throws -> [Step] {
        let plan = places.plan
        if let holding = reached.holding { try letGo(holding, places) }
        switch plan.kind {
        case .trash:
            if plan.mark.fits(try places.source()?.facts()) { return [] }
            return [.trashed(plan.source, to: isAfterCrash ? locate(plan.mark, near: try places.source()) : nil, plan.mark)]
        case .mark: return try settleMarks(places)
        case .remove: return try settleRemoval(places, reached, isAfterCrash, &late)
        case .make: return try settleMaking(places, reached)
        case .move where plan.old == nil: return try settleRenaming(places, reached)
        case .move, .copy, .cross:
            do { _ = try places.target() } catch {
                // The other disk was pulled out. What is on it is looked at when it is there again, but the original must not wait for that,
                // unless a part of it may be gone already.
                if plan.kind == .cross, !(reached.isRemoving && isAfterCrash) { try comeBack(places) }
                throw error
            }
            var reached = reached
            if isAfterCrash, reached.placing == nil { reached.placing = try unnoted(places) }
            guard let placing = reached.placing, try isPlaced(placing, places) else {
                // The copy was whole and has been put elsewhere since. The original was going away already, so a part of it may be gone.
                let isWhole = try !reached.isRemoving || isOriginalWhole(places, reached.placing?.print)
                try takeBack(places, reached.placing)
                if isWhole { return [] }
                rests.append(.init(path: try places.sourcePath(), copy: try reached.placing.flatMap { locate($0.mark, near: try places.target()) }))
                return [.partGone(try places.sourcePath())]
            }
            var steps: [Step] = []
            if plan.old != nil {
                do { steps = try putAwayOld(places, placing, reached) } catch let trouble as Trouble {
                    // No Trash for the old one: everything back as it was.
                    guard try exchangeBack(places, placing) else { throw trouble }
                    if !isAfterCrash { late = trouble }
                    return []
                }
            }
            let from = try places.sourcePath(), goal = try places.targetPath()
            if plan.kind == .move { return steps + [.moved(from, goal, placing.mark)] }
            steps.append(.made(goal, print: placing.print, twin: from))
            return plan.kind == .copy ? steps : try steps + removeOriginal(places, reached, goal, placing.print, isAfterCrash, &late)
        }
    }

    /// The real one is still where it was, so only the empty one has the name.
    private func letGo(_ holding: (path: String, from: String), _ places: Places) throws {
        func place(_ path: String) throws -> Spot? {
            let (folder, name) = Worker.split(path), plan = places.plan
            for (planned, find) in [(plan.source, places.source), (plan.target, places.target), (plan.work ?? "", places.work), (plan.leaving ?? "", places.leaving)] where Worker.split(planned).folder == folder {
                return try find().map { Spot(folder: $0.folder, name: name) }
            }
            if plan.kind == .make, folder == plan.work, let box = try places.work() {
                // Already gone, if everything out of it is in its place.
                do { return Spot(folder: try Folder(box.name, in: box.folder), name: name) } catch Trouble.notThere { return nil }
            }
            return nil
        }
        if try place(holding.from)?.facts() != nil, let held = try place(holding.path) { try hand.removeHolder(held.name, in: held.folder) }
    }

    /// Out of the hidden folder: to its place, or if that is taken by now, beside it.
    private func show(_ hidden: Spot, at place: Spot?) throws {
        guard let place else { throw Trouble.notThere }
        do { try hand.relocate(hidden.folder, hidden.name, to: place.folder, place.name) } catch Trouble.taken {
            try hand.relocate(hidden.folder, hidden.name, to: place.folder, try Names.free(place.name, in: place.folder, isFolder: hidden.facts()?.kind == .folder, isCopy: false))
        }
    }
    /// The original, if it waits to be removed, back to where it came from.
    private func comeBack(_ places: Places) throws { if let leaving = try places.leaving(), try leaving.facts() != nil { try show(leaving, at: places.source()) } }

    /// On a disk without room for marks the system takes "._x" along when x is moved, and removes it with x. If it is a file of somebody's own, it goes back.
    private func keepNeighbour(_ leaving: Spot, _ places: Places) throws {
        let name = "._" + leaving.name
        guard leaving.folder.facts(orNil: name) != nil, !leaving.folder.can(1, VOL_CAP_INT_EXTENDED_ATTR), !leaving.folder.isNotes(name) else { return }
        try show(Spot(folder: leaving.folder, name: name), at: places.source().map { Spot(folder: $0.folder, name: name) })
    }

    /// Compared with what the copy was like. The original waits in the hidden folder, or has come back already.
    private func isOriginalWhole(_ places: Places, _ print: UInt64?) throws -> Bool {
        for spot in [try places.leaving(), try places.source()] {
            guard let spot, let there = try spot.facts(), places.plan.mark.fits(there) else { continue }
            return try there.kind != .folder || hand.fingerprint(spot.folder, spot.name) == print
        }
        return false
    }

    private func settleRemoval(_ places: Places, _ reached: Reached, _ isAfterCrash: Bool, _ late: inout Trouble?) throws -> [Step] {
        guard reached.isRemoving else { try comeBack(places); return [] }
        guard places.plan.leaving != nil else {
            // It was deleted where it is. If it is still there, perhaps not all of it is.
            guard let source = try places.source(), places.plan.mark.fits(try source.facts()) else { return [.removed(try places.sourcePath(), twin: nil)] }
            guard reached.removed > 0 || isAfterCrash else { return [] }
            late = .partDeleted
            if isAfterCrash { rests.append(.init(path: try places.sourcePath(), isDeleted: true)) }
            return [.partGone(try places.sourcePath())]
        }
        guard let leaving = try places.leaving() else { return [] }
        var removed = 0
        do { if try leaving.facts() != nil { try keepNeighbour(leaving, places); try hand.remove(leaving.name, in: leaving.folder, force: true, isKnown: places.plan.target.isEmpty ? nil : known(reached, places.plan.target)) { removed += 1; try course.add(1) } } } catch let trouble as Trouble {
            if try leaving.facts() != nil {
                // What can't be deleted, or was not when it was stopped, shows itself again.
                try comeBack(places)
                guard removed > 0 || isAfterCrash else { late = trouble; return [] }
                late = trouble == .stopped ? .stopped : .partDeleted
                if isAfterCrash { rests.append(.init(path: try places.sourcePath(), isDeleted: true)) }
                return [.partGone(try places.sourcePath())]
            }
        }
        return [.removed(try places.sourcePath(), twin: places.plan.target.isEmpty ? nil : places.plan.target)]
    }

    private func settleRenaming(_ places: Places, _ reached: Reached) throws -> [Step] {
        // It may have been saved anew just before it was moved.
        let mark = reached.placing?.mark ?? places.plan.mark, name = Worker.name(places.plan.target)
        guard try mark.fits(places.target()?.facts()) || reached.placing != nil else { return [] }
        let isGone = try !mark.fits(places.source()?.facts()), isRenamed = try isGone || places.target()?.folder.names().contains { $0.utf8.elementsEqual(name.utf8) } == true
        return try isRenamed ? [.moved(places.sourcePath(), places.targetPath(), mark)] : []
    }

    private func isPlaced(_ placing: (mark: Mark, print: UInt64), _ places: Places) throws -> Bool {
        let there = try places.target()?.facts(), plan = places.plan
        if placing.mark.fits(there) { return true }
        // Someone has put something else there since. The old one is still ours to keep.
        if let old = plan.old, old.fits(try places.work()?.facts()) { return true }
        // Some disks give an item another number when it is renamed.
        guard plan.kind != .move, there != nil, let target = try places.target(), try places.work()?.facts() == nil else { return false }
        return try hand.fingerprint(target.folder, target.name) == placing.print
    }

    /// The note of it is missing, but what it replaces waits in its hidden folder already. So the new one was whole and has got the place, if it is still the same.
    private func unnoted(_ places: Places) throws -> (mark: Mark, print: UInt64)? {
        if places.plan.kind == .copy, places.plan.old == nil { return try unnotedCopy(places) }
        guard let old = places.plan.old, let target = try places.target(), let there = try target.facts(), try old.fits(places.work()?.facts()) else { return nil }
        if places.plan.kind == .move { return places.plan.mark.fits(there) ? (Mark(there), 0) : nil }
        for spot in [try places.source(), try places.leaving()] {
            guard let spot, places.plan.mark.fits(try spot.facts()) else { continue }
            do { try hand.compare(spot.folder, spot.name, target.folder, target.name, course) } catch Trouble.stopped { throw Trouble.stopped } catch { return nil }
            return (Mark(there), try hand.fingerprint(target.folder, target.name))
        }
        return nil
    }

    /// The same for a copy to another disk that replaced nothing. A copy has the date of its original, and it has left the hidden folder.
    /// Whether it is whole is looked at later.
    private func unnotedCopy(_ places: Places) throws -> (mark: Mark, print: UInt64)? {
        guard places.plan.targetDisk != journal.disk, try places.work()?.facts() == nil, let target = try places.target(), let there = try target.facts(),
              let original = try places.source()?.facts(), places.plan.mark.fits(original), there.kind == original.kind else { return nil }
        // FAT rounds to two seconds.
        let (a, b) = (there.created, original.created)
        guard a.tv_sec == b.tv_sec && a.tv_nsec == b.tv_nsec || a.tv_nsec % 10_000_000 == 0 && abs(a.tv_sec - b.tv_sec) <= 2 else { return nil }
        return (Mark(there), try hand.fingerprint(target.folder, target.name))
    }

    /// Not in its place, or no longer: back with it.
    private func takeBack(_ places: Places, _ placing: (mark: Mark, print: UInt64)?) throws {
        if let work = try places.work(), let there = try work.facts() {
            if placing == nil, let old = places.plan.old, old.fits(there), let target = try places.target() {
                // The old one, and what has its name now is not known. Never remove it.
                let name = try Names.free(target.name, in: target.folder, isFolder: there.kind == .folder, isCopy: false)
                try hand.relocate(work.folder, work.name, to: target.folder, name)
                beside.append(name)
            } else if let placing, !placing.mark.fits(there) { try show(work, at: places.target()) }
            else if places.plan.kind == .move { try show(work, at: places.source()) }
            else { try hand.remove(work.name, in: work.folder, force: true) }
        }
        // The original is never removed when the copy can't be seen.
        if places.plan.kind == .cross { try comeBack(places) }
    }

    /// What was replaced goes from the hidden folder to the Trash.
    private func putAwayOld(_ places: Places, _ placing: (mark: Mark, print: UInt64), _ reached: Reached) throws -> [Step] {
        guard let old = places.plan.old else { return [] }
        let goal = try places.targetPath()
        guard let work = try places.work(), let there = try work.facts() else { return [.trashed(goal, to: locate(old, near: try places.target()), old)] }
        // Newer than what the user was asked about: it must not go, unless the original is on its way already.
        let isNewer = try reached.old.map { $0 != there } ?? (!old.fits(there) && places.leaving()?.facts() == nil && !reached.isRemoving)
        if isNewer, try placing.mark.fits(places.target()?.facts()) { throw Trouble.changedMeanwhile }
        return [.trashed(goal, to: try putInTrash(work.folder, work.name), Mark(there))]
    }
    /// The old one gets its place again. False if it is no longer in the hidden folder.
    private func exchangeBack(_ places: Places, _ placing: (mark: Mark, print: UInt64)) throws -> Bool {
        guard let work = try places.work(), try work.facts() != nil, let target = try places.target() else { return false }
        try hand.swap(work.folder, work.name, with: target.folder, target.name)
        if places.plan.kind == .move { try show(work, at: places.source()) }
        // The copy could be seen for a moment. If someone has written into it, it stays, beside the other.
        else if try hand.fingerprint(work.folder, work.name) == placing.print { try hand.remove(work.name, in: work.folder, force: true) } else { try show(work, at: target) }
        try comeBack(places)
        return true
    }

    /// Whether a file is as it was at the last look. After a crash nobody knows that, so it is compared with its `twin` instead.
    private func known(_ reached: Reached, _ twin: String) -> Hand.Known {
        { [hand, course] path, folder, name in
            guard let seen = reached.seen else {
                let (above, other) = Worker.split(twin + path)
                do { try hand.compare(folder, name, Folder(above), other, course); return true } catch Trouble.stopped { throw Trouble.stopped } catch { return false }
            }
            // What the system itself has put beside a file on a disk without room for its marks is not among them.
            guard let then = seen[path] else { return name.hasPrefix("._") && !folder.can(1, VOL_CAP_INT_EXTENDED_ATTR) && folder.isNotes(name) }
            return try folder.facts(name).map { $0.size == then.size && $0.modified == then.modified } ?? false
        }
    }

    /// The last part of a move to another disk.
    /// `print`: what the copy was like when it was whole.
    private func removeOriginal(_ places: Places, _ reached: Reached, _ goal: String, _ print: UInt64, _ isAfterCrash: Bool, _ late: inout Trouble?) throws -> [Step] {
        // The original stays, so there are two now. Nothing is lost.
        guard reached.isRemoving else { try comeBack(places); return [] }
        let from = try places.sourcePath(), leaving = try places.leaving()
        if try leaving?.facts() == nil, places.plan.mark.fits(try places.source()?.facts()) {
            // It has come back already.
            if try isOriginalWhole(places, print) { return [] }
            if isAfterCrash { rests.append(.init(path: from, copy: goal)) }
            return [.partGone(from)]
        }
        var removed = 0
        do { if let leaving, try leaving.facts() != nil { try keepNeighbour(leaving, places); try hand.remove(leaving.name, in: leaving.folder, force: true, isKnown: known(reached, goal)) { removed += 1; try? course.add(1) } } } catch {
            // Stopped while it was compared after a crash: the next start goes on.
            if error as? Trouble == .stopped { throw error }
            try comeBack(places)
            late = removed == 0 && error as? Trouble == .changedMeanwhile ? .originalStays : .restStays
            if isAfterCrash { rests.append(.init(path: from, copy: goal)) }
            return removed > 0 || isAfterCrash ? [.partGone(from)] : []
        }
        return [.removed(from, twin: goal, marks: places.plan.marks)]
    }

    /// A folder of a note: at its path, or by its number wherever it is now. Nil if it is gone. If its disk is away, nothing can be said and the next start tries again.
    func find(_ path: String, _ number: UInt64, _ disk: String) throws -> Folder? {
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
    private func locate(_ mark: Mark, near: Spot?) -> String? {
        guard let path = near?.folder.path(ofItem: mark.number) else { return nil }
        let (folder, name) = Worker.split(path)
        return mark.fits((try? Folder(folder))?.facts(orNil: name)) ? path : nil
    }
}
