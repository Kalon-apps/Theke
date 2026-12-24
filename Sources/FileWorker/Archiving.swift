import Archives
import Darwin
import Foundation

/// Archives: made from files, and files taken out of them. What is made grows in a hidden folder beside its place and gets there in one step.
extension Worker {
    // MARK: Making one

    func compress(_ paths: [String], _ goal: String, _ kind: ArchiveKind, _ outcome: inout Outcome) throws {
        let (parent, name) = Worker.split(goal)
        // It is called after what is in it, and that may have a ":".
        if let trouble = Names.check(name, was: paths.first.map(Worker.name) ?? "") { throw trouble }
        let target = try Folder(parent)
        outcome.places[target.path] = parent
        var items: [(folder: Folder, name: String, new: String)] = [], taken: Set<String> = [], leftOut: [Outcome.Problem] = []
        for path in paths {
            let (folder, given) = Worker.split(path), source = try Folder(folder), name = source.stored(given)
            guard let facts = try source.facts(name) else { hand.culprit = [given]; throw Trouble.notThere }
            if facts.kind == .folder, try Worker.isInside(target, facts) { throw Trouble.intoItself }
            // Two of the same name can come from different folders.
            var new = name, n = 0
            while !taken.insert(new.lowercased()).inserted { n += 1; new = Names.next(name, isFolder: facts.kind == .folder, isCopy: false, n) }
            items.append((source, name, new))
            try hand.walk(source, name) { _, facts in course.total += (facts.kind == .file ? facts.size : 0) + 1; guard course.goOn() else { throw Trouble.stopped } }
        }
        guard let first = items.first else { throw Trouble.notThere }
        try each([goal], &outcome) { _ in
            try self.build(from: first.folder, first.name, in: target) { box in
                let file = try self.hand.newFile(name, in: box, mode: 0o666)
                defer { Darwin.close(file) }
                try Worker.asTrouble {
                    let packer = try Packer(self.hand, self.course, kind, file)
                    for item in items { try packer.add(item.folder, item.name, as: item.new, isAlone: items.count == 1) }
                    try packer.close()
                    leftOut = packer.leftOut
                }
                return (name, name)
            }
        }
        outcome.problems += leftOut
    }

    // MARK: Taking out

    /// One thing at the top goes to the folder as it is, several into a new folder with the name of the archive, so that they don't get lost among others.
    func extract(_ archives: [String], _ folder: String, _ only: [String]?, _ password: String?, _ outcome: inout Outcome) throws {
        hand.culprit = [Worker.name(folder)]
        let target = try Folder(folder)
        hand.culprit = []
        outcome.places[target.path] = folder
        for path in archives { let (parent, name) = Worker.split(path); course.total += (try? Folder(parent))?.facts(orNil: name)?.size ?? 0 }
        var leftOut: [Outcome.Problem] = []
        try each(archives, &outcome) { path in
            let archive = try self.hand.archive(path), stem = Names.split(Worker.name(path), isFolder: false).stem
            defer { close(archive.file) }
            self.course.name = Worker.name(path)
            return try self.build(from: archive.folder, archive.name, in: target) { box in
                let unpacker = Unpacker(self.hand, self.course, box, archive.file, only)
                try Worker.asTrouble { try unpacker.takeOut(name: Worker.name(path), password: password) }
                leftOut += unpacker.leftOut
                // On a disk without room for marks, the system itself puts a "._x" beside each x.
                let tops = try box.items().filter { $0 != ".DS_Store" }
                guard !tops.isEmpty else { throw unpacker.leftOut.first?.trouble ?? Trouble.nothingInside }
                // One that is hidden would seem to have got lost.
                if tops.count == 1, let one = tops.first, !one.hasPrefix(".") { return (one, one) }
                return (nil, stem)
            }
        }
        outcome.problems += leftOut
    }
    /// What goes wrong in an archive, said in the words of this module.
    static func asTrouble(_ work: () throws -> Void) throws {
        do { try work() } catch let trouble as ArchiveTrouble { throw Trouble(trouble) } catch let error as SystemError { throw Trouble(error.number) }
    }

    // MARK: Something new

    /// Makes something new in a folder, whole or not at all. `fill` gets an empty folder that nobody sees, and says what of it is wanted, nil for all of it as one folder, and the name it shall have.
    func build(from source: Folder, _ name: String, in target: Folder, _ fill: (Folder) throws -> (part: String?, name: String)) throws -> String {
        guard let facts = try source.facts(name) else { throw Trouble.notThere }
        let work = try workFolder(in: target), box = "new"
        var goal = ""
        let plan = Plan(kind: .make, source: source.path(name), target: target.path(box), work: work.path(box), mark: Mark(facts), sourceDisk: source.volume, targetDisk: target.volume, sourceFolder: source.number, targetFolder: target.number)
        try item(plan, source, target) { reached in
            try hand.makeFolder(box, in: work)
            let inside = try Folder(box, in: work), (part, wanted) = try fill(inside)
            let (folder, name) = part.map { (inside, $0) } ?? (work, box)
            guard let ready = try folder.facts(name) else { throw Trouble.changedMeanwhile }
            // Nothing is seen before all of it is on the disk, so there is never one that a power cut has left in part.
            hand.beforeChange?("sync")
            _ = sync_volume_np(work.path, SYNC_VOLUME_WAIT | SYNC_VOLUME_FULLSYNC)
            goal = try target.facts(wanted) == nil ? wanted : Names.free(wanted, in: target, isFolder: ready.kind == .folder, isCopy: false)
            let placing = (mark: Mark(ready), print: try hand.fingerprint(folder, name))
            guard course.goOn() else { throw Trouble.stopped }
            try journal.add(.naming(goal))
            try journal.add(.placing(placing.mark, print: placing.print))
            (reached.name, reached.placing) = (goal, placing)
            try hand.relocate(folder, name, to: target, goal)
        }
        return target.path(goal)
    }

    /// Afterwards, or after a crash: it stands in its place, or nothing is left of it. What it was made from was never touched.
    func settleMaking(_ places: Places, _ reached: Reached) throws -> [Step] {
        let box = try places.work(), goal = try places.target().map { Spot(folder: $0.folder, name: reached.name ?? $0.name) }
        var isPlaced = false
        if let placing = reached.placing, let goal, let there = try goal.facts() {
            // Some disks give an item another number when it is renamed.
            isPlaced = try placing.mark.fits(there) || box.map(isEmpty) != false && hand.fingerprint(goal.folder, goal.name) == placing.print
        }
        if let box, try box.facts() != nil { try hand.remove(box.name, in: box.folder, force: true) }
        guard isPlaced, let goal, let placing = reached.placing else { return [] }
        return [.made(goal.path, print: placing.print, twin: nil)]
    }
    /// What was built is gone from where it was built: nothing is there, or a folder with nothing of its own in it.
    private func isEmpty(_ box: Spot) throws -> Bool {
        guard let facts = try box.facts() else { return true }
        return try facts.kind == .folder && Folder(box.name, in: box.folder).names().allSatisfy { $0 == ".DS_Store" || $0.hasPrefix("._") }
    }
}

extension Trouble {
    public init(_ trouble: ArchiveTrouble) {
        self = switch trouble {
        case .noArchive: .noArchive
        case .damaged: .damaged
        case .unknownPacking: .unknownPacking
        case .needsPassword: .password(isWrong: false)
        case .wrongPassword: .password(isWrong: true)
        }
    }
}
