import Archives
import Darwin

/// Takes things out of an archive into one folder. The archive is not trusted about anything: every name is taken apart, every folder on the way is opened
/// by us and never through a link, nothing that is there is written over, and what is written is counted.
final class Unpacker {
    private let hand: Hand, course: Course, root: Folder, file: Int32, only: Set<String>?
    /// Each with the reason why it could not be made.
    private(set) var leftOut: [Outcome.Problem] = []
    /// The mark that macOS gives to what was downloaded. It goes on to all that comes out.
    private let download: [Archives.Marks.Mark]
    /// The folders on the way to the last item, open.
    private var way: [(name: String, folder: Folder)] = []
    /// Folders get their dates and permissions at the end, when nothing more is put into them.
    private var folders: [[String]: ArchiveReader.Item] = [:]
    /// Marks whose item has not come yet.
    private var early: [[String]: [Archives.Marks.Mark]] = [:]
    private var earlySize = 0
    /// The last marks, if their item is there already. They are given to it when it is clear that they don't belong to a newer version of it.
    private var last: (whole: [String], path: [String], marks: [Archives.Marks.Mark], size: Int)?
    /// The files that have got the name they have in the archive, by the hash of their whole way in it, because there can be a million of them.
    private var made: Set<Int> = []
    /// How many bytes may still be written.
    private var room: Int64
    static let mostMarks = 32 << 20

    init(_ hand: Hand, _ course: Course, _ root: Folder, _ file: Int32, _ only: [String]?) {
        (self.hand, self.course, self.root, self.file) = (hand, course, root, file)
        self.only = only.map(Set.init)
        download = hand.marks(file).filter { $0.name == Hand.downloadMark }
        // The disk is not filled to its last byte, because macOS needs some for itself.
        let free = root.mostRoom
        room = free - min(free / 20, 1 << 30)
        hand.mark(root.descriptor, download)
    }

    func takeOut(name: String, password: String?) throws {
        func open() throws -> ArchiveReader { try ArchiveReader(file, name: name, password: password) { [course] in try course.add(Int64($0)) } }
        let size = hand.now(file)?.size ?? 0
        // Far more than anybody packs that well: made to fill the disk.
        let most = max(hand.mostFromSmall, size.multipliedReportingOverflow(by: 1000).partialValue), isBounded = most < room
        room = min(room, most)
        do {
            let reader = try open()
            if reader.isQuick {
                // What it says of its sizes is enough to know that it doesn't fit.
                let first = try open()
                var sum: Int64 = 0
                while let item = try first.next() {
                    guard item.kind == .file, parts(item.path).flatMap(chosen) != nil else { continue }
                    sum = sum.addingReportingOverflow(item.size ?? 0).partialValue
                    guard sum >= 0, sum <= room else { throw Trouble.full }
                }
            }
            course.hasWritten = true
            while let item = try reader.next() { try take(item, reader) }
        } catch Trouble.full where isBounded { throw Trouble.endless }
        giveLast()
        // Their items never came.
        for (path, marks) in early where !join(marks, to: path) { try write(Archives.Marks.pack(marks), beside: path) }
        for (path, item) in folders.sorted(by: { $1.key.lexicographicallyPrecedes($0.key) }) {
            guard let folder = try? enter(path) else { continue }
            // One that nobody could look into could not be moved either.
            hand.finish(folder.descriptor, item.mode | 0o500, item)
        }
        way = []
    }

    // MARK: One item

    private func parts(_ path: String) -> [String]? { ArchiveReader.Item.parts(path) }
    /// What of the way is wanted, from the chosen item on. Nil if it wasn't chosen.
    private func chosen(_ parts: [String]) -> [String]? {
        guard let only else { return parts }
        return parts.indices.first { only.contains(parts[...$0].joined(separator: "/")) }.map { Array(parts[$0...]) }
    }

    private func take(_ item: ArchiveReader.Item, _ reader: ArchiveReader) throws {
        guard course.goOn() else { throw Trouble.stopped }
        if item.isFrame { return }
        let noted = (item.size ?? 0) <= Unpacker.mostMarks ? item.noted : nil
        guard let parts = noted ?? parts(item.path) else { return leaveOut(item.path, .leadsOut) }
        guard let path = chosen(parts) else { return }
        course.name = path.last!
        do {
            if noted != nil { return try takeNote(parts, path, reader) }
            if let last, last.whole == parts, item.isPlain, made.contains(parts.hashValue) {
                early[path] = last.marks
                try countEarly(last.size)
                self.last = nil
            } else { giveLast() }
            switch item.kind {
            case .folder:
                hand.mark(try enter(path, isMaking: true).descriptor, early.removeValue(forKey: path) ?? [])
                folders[path] = item
            case .file: try makeFile(path, of: parts, item, reader)
            case .link(let goal):
                guard !goal.isEmpty else { throw Trouble.special(path.last!) }
                let (folder, name) = try place(path)
                do { try hand.makeLink(name, in: folder, to: goal) } catch Trouble.other(ENOTSUP) { throw Trouble.special(name) }
                hand.finishLink(name, in: folder, item)
            case .twin(let other): try makeTwin(path, of: parts, other, item, reader)
            case .special: throw Trouble.special(path.last!)
            }
        } catch let trouble as Trouble {
            // These say something about the one item. Everything else would go wrong with the next one, too.
            switch trouble {
            case .special, .leadsOut, .tooLong, .taken, .badName, .needsOther: leaveOut(path.joined(separator: "/"), trouble)
            default: throw trouble
            }
        }
    }
    private func leaveOut(_ path: String, _ trouble: Trouble) { if leftOut.count < 10_000 { leftOut.append(.init(name: path, trouble: trouble)) } }

    // MARK: Folders

    /// The open folder at the end of a way. Each one on it is opened from the one before, so that a link never leads elsewhere.
    @discardableResult private func enter(_ path: [String], isMaking: Bool = false) throws -> Folder {
        var known = 0
        while known < min(way.count, path.count), way[known].name == path[known] { known += 1 }
        way.removeSubrange(known...)
        for name in path[known...] {
            let here = way.last?.folder ?? root
            let there = try facts(name, in: here)
            if there == nil {
                guard isMaking else { throw Trouble.notThere }
                try named { try hand.makeFolder(name, in: here) }
            } else if there?.kind != .folder { throw there?.kind == .link ? Trouble.leadsOut : Trouble.taken }
            let next = try Folder(name, in: here)
            if there == nil { hand.mark(next.descriptor, download) }
            way.append((name, next))
        }
        return way.last?.folder ?? root
    }
    /// The folder an item goes into, and a name that is free there. Two names can be the same for the disk, as "a" and "A".
    /// `whole` is the way of a file in the archive. If the same comes again, it is a newer version, as in a tar that was updated: it gets the name, and
    /// the older one is kept under another. Nothing else gives its name away.
    private func place(_ path: [String], of whole: [String]? = nil) throws -> (folder: Folder, name: String) {
        // No program could use a longer one.
        guard root.path.utf8.count + path.reduce(0, { $0 + $1.utf8.count + 1 }) < Int(MAXPATHLEN) else { throw Trouble.tooLong }
        let folder = try enter(path.dropLast(), isMaking: true), name = path.last!
        guard let there = try facts(name, in: folder) else {
            if let whole { made.insert(whole.hashValue) }
            return (folder, name)
        }
        let free = try Names.free(name, in: folder, isFolder: false, isCopy: false)
        guard let whole, there.kind == .file, made.contains(whole.hashValue) else { return (folder, free) }
        try hand.relocate(folder, name, to: folder, free)
        return (folder, name)
    }
    private func facts(_ name: String, in folder: Folder) throws -> Facts? { try named { try folder.facts(name) } }
    /// macOS refuses some names that others allow.
    private func named<T>(_ work: () throws -> T) throws -> T { do { return try work() } catch Trouble.other(EILSEQ) { throw Trouble.badName } }

    // MARK: Files

    private func makeFile(_ path: [String], of whole: [String]?, _ item: ArchiveReader.Item, _ reader: ArchiveReader) throws {
        if let size = item.size, size > room { throw Trouble.full }
        let (folder, name) = try place(path, of: whole)
        let new = try named { try hand.newFile(name, in: folder) }
        defer { close(new) }
        var end: Int64 = 0
        try reader.read { bytes, offset in
            // Nothing between what was written and this: a hole.
            let (last, isTooFar) = offset.addingReportingOverflow(Int64(bytes.count))
            guard !isTooFar, last >= end else { throw Trouble.damaged }
            room -= last - end
            guard room >= 0 else { throw Trouble.full }
            try hand.put(bytes, to: new, at: offset)
            end = last
            try course.add(0)
        }
        // A hole at the end.
        if let size = item.size, size > end { room -= size - end; try hand.stretch(new, to: size) }
        hand.mark(new, download + (early.removeValue(forKey: path) ?? []))
        hand.finish(new, item.mode, item)
    }

    /// Another name of a file that came before. It becomes a file of its own, which on most disks takes no room until one of them is changed.
    private func makeTwin(_ path: [String], of whole: [String], _ other: String, _ item: ArchiveReader.Item, _ reader: ArchiveReader) throws {
        guard let parts = parts(other) else { throw Trouble.leadsOut }
        guard let first = chosen(parts) else { throw Trouble.needsOther(parts.last!) }
        // In some archives only the last of them has the content.
        let hasContent = item.size.map { $0 > 0 } == true
        func original() throws -> Folder {
            do {
                let folder = try enter(first.dropLast())
                guard try folder.facts(first.last!)?.kind == .file else { throw Trouble.needsOther(first.last!) }
                return folder
            } catch Trouble.notThere { throw Trouble.needsOther(first.last!) }
        }
        let source = try original(), facts = try source.facts(first.last!)!, size = facts.size
        // Another name of itself is no newer version.
        let isItself = (try? enter(path.dropLast()))?.facts(orNil: path.last!)?.isSameItem(as: facts) == true, whole = isItself ? nil : whole
        if hasContent {
            try makeFile(path, of: whole, item, reader)
            guard size == 0, first != path else { return }
            try hand.remove(first.last!, in: source)
            return try copy(path, to: first)
        }
        room -= size
        guard room >= 0 else { throw Trouble.full }
        try copy(first, to: path, of: whole)
    }
    private func copy(_ from: [String], to: [String], of whole: [String]? = nil) throws {
        let source = try enter(from.dropLast()), (folder, name) = try place(to, of: whole)
        // The bytes it writes, if it has to, are none of the archive.
        try hand.copy(source, from.last!, to: folder, name, Course(goOn: course.goOn))
    }

    // MARK: Marks

    /// What macOS has noted beside an item becomes a part of it again. It can come before the item or after it.
    private func takeNote(_ whole: [String], _ path: [String], _ reader: ArchiveReader) throws {
        var bytes: [UInt8] = []
        try reader.read { piece, _ in
            guard bytes.count + piece.count <= Unpacker.mostMarks else { throw Trouble.damaged }
            bytes += piece
        }
        guard let marks = Archives.Marks.unpack(bytes)?.filter({ Hand.isForAll($0.name) }) else {
            // A file of its own that only has such a name. It was not asked for if something else was.
            if only == nil { try write(bytes, beside: path) }
            return
        }
        giveLast()
        if (try? enter(path.dropLast()))?.facts(orNil: path.last!) != nil { return last = (whole, path, marks, bytes.count) }
        early[path] = marks
        try countEarly(bytes.count)
    }
    private func countEarly(_ size: Int) throws {
        earlySize += size
        guard earlySize <= Unpacker.mostMarks * 2 else { throw Trouble.damaged }
    }
    private func giveLast() {
        if let last { _ = join(last.marks, to: last.path) }
        last = nil
    }
    /// To an item that is there. False if there is none.
    private func join(_ marks: [Archives.Marks.Mark], to path: [String]) -> Bool {
        guard let folder = try? enter(path.dropLast()), let facts = folder.facts(orNil: path.last!) else { return false }
        hand.mark(path.last!, in: folder, facts, marks)
        return true
    }
    /// A file, as it was in the archive.
    private func write(_ bytes: [UInt8], beside path: [String]) throws {
        room -= Int64(bytes.count)
        guard room >= 0 else { throw Trouble.full }
        let (folder, name) = try place(path.dropLast() + ["._" + path.last!]), new = try named { try hand.newFile(name, in: folder) }
        defer { close(new) }
        try bytes.withUnsafeBytes { try hand.put($0, to: new, at: 0) }
        hand.mark(new, download)
    }
}
