import Archives
import Darwin

/// Puts files into an archive.
final class Packer {
    private let hand: Hand, course: Course, isZip: Bool, writer: ArchiveWriter
    /// Pipes and the like, which can't be in an archive.
    private(set) var leftOut: [Outcome.Problem] = []
    private let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 1 << 20, alignment: 4096)

    init(_ hand: Hand, _ course: Course, _ kind: ArchiveKind, _ file: Int32) throws {
        (self.hand, self.course, isZip) = (hand, course, kind == .zip)
        course.hasWritten = true
        writer = try ArchiveWriter(isZip: isZip, packing: kind == .tarGz ? .gzip : kind == .tarXz ? .xz : .none) { try hand.put($0, to: file, at: nil) }
    }
    deinit { buffer.deallocate() }
    func close() throws { try writer.close() }

    /// `isAlone`: nothing else was chosen.
    func add(_ folder: Folder, _ name: String, as path: String, isAlone: Bool = false) throws {
        // The Finder writes down there how its windows stood.
        guard name != ".DS_Store" || isAlone else { return }
        try hand.naming(name) {
            guard let facts = try folder.facts(name) else { throw Trouble.notThere }
            course.name = name
            try course.add(1)
            switch facts.kind {
            case .special: leftOut.append(.init(name: name, trouble: .special(name)))
            case .link: try put(path, .link(String(cString: folder.goal(ofLink: name))), facts)
            case .folder:
                let inside = try Folder(name, in: folder)
                try joining(path, facts, Packer.wanted(hand.marks(inside.descriptor))) { try put(path + "/", .folder, facts) }
                for child in try inside.items().sorted() { try add(inside, child, as: path + "/" + child) }
            case .file:
                let file = openat(folder.descriptor, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
                guard file >= 0 else { throw Trouble(errno) }
                defer { Darwin.close(file) }
                guard hand.now(file) == facts else { throw Trouble.changedMeanwhile }
                try joining(path, facts, Packer.wanted(hand.marks(file))) {
                    try put(path, .file, facts)
                    try content(file, facts.size)
                }
                guard hand.now(file) == facts else { throw Trouble.changedMeanwhile }
            }
        }
    }
    private static func wanted(_ marks: [Archives.Marks.Mark]) -> [Archives.Marks.Mark] { marks.filter { Hand.isForAll($0.name) } }
    private func put(_ path: String, _ kind: ArchiveReader.Item.Kind, _ facts: Facts, size: Int64? = nil) throws {
        try writer.add(path, kind, size: size ?? (kind == .file ? facts.size : 0), mode: size == nil ? facts.mode & 0o777 : 0o644, modified: facts.changed, created: facts.created)
    }
    private func content(_ file: Int32, _ size: Int64) throws {
        var left = size
        while left > 0 {
            let count = read(file, buffer.baseAddress, Int(min(Int64(buffer.count), left)))
            if count < 0 { if errno == EINTR { continue }; throw Trouble(errno) }
            guard count > 0 else { throw Trouble.changedMeanwhile }
            try writer.data(UnsafeRawBufferPointer(rebasing: buffer[..<count]))
            left -= Int64(count)
            try course.add(Int64(count))
        }
    }
    /// Tags and other marks go where macOS itself looks for them: in a zip into a folder of their own, in a tar right before the item.
    private func joining(_ path: String, _ facts: Facts, _ marks: [Archives.Marks.Mark], _ put: () throws -> Void) throws {
        func note() throws {
            guard !marks.isEmpty else { return }
            let bytes = Archives.Marks.pack(marks), (folder, name) = Worker.split(path), beside = (folder.isEmpty ? "" : folder + "/") + "._" + name
            try self.put(isZip ? "__MACOSX/" + beside : beside, .file, facts, size: Int64(bytes.count))
            try bytes.withUnsafeBytes(writer.data)
        }
        if !isZip { try note() }
        try put()
        if isZip { try note() }
    }
}
