import Darwin

/// How the names in an archive are taken apart: the same for looking and for taking out, so that what is seen is what comes out.
extension ArchiveReader.Item {
    /// The way below the folder. Nil if it leads out.
    public static func parts(_ path: String) -> [String]? {
        let parts = path.utf8.split(separator: 47).map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "." }
        return parts.isEmpty || parts.contains("..") ? nil : parts
    }
    /// The folder of everything itself, "./" in many archives, or the one in which macOS keeps its notes.
    public var isFrame: Bool {
        kind == .folder && (path.utf8.allSatisfy { $0 == 46 || $0 == 47 } && !path.contains("..") || ArchiveReader.Item.parts(path)?.first == "__MACOSX")
    }
    /// If it is a note of macOS with the tags and other marks of an item: the way of that item.
    public var noted: [String]? {
        guard kind == .file, var parts = ArchiveReader.Item.parts(path), parts.last!.hasPrefix("._"), parts.last!.utf8.count > 2 else { return nil }
        if parts[0] == "__MACOSX", parts.count > 1 { parts.removeFirst() }
        parts[parts.count - 1].removeFirst(2)
        return parts
    }
}

/// What is in an archive, folder by folder. Only the names are read.
public final class ArchiveContents: Sendable {
    public struct Child: Sendable {
        public enum Kind: Sendable { case file, folder, link, special }
        public let name: String
        public let kind: Kind
        public var size: Int64 = 0
        public var mode: UInt16 = 0o755
        /// Seconds since 1970, 0 if not known.
        public var modified = 0, created = 0
        /// Its content needs a password.
        public var isSecret = false
        /// How much has to be unpacked to get to it.
        public var before: Int64 = 0
    }
    public struct Stopped: Error {}
    /// By the way from the top, which is "" itself.
    private let folders: [String: [Child]]
    /// All ways together may be so long. A made-up archive could have a folder in a folder a million times.
    private static let mostNames = 512 << 20

    /// `goOn` is asked often; false ends it with `Stopped`.
    public init(_ file: Int32, name: String, goOn: @escaping () -> Bool) throws {
        let reader = try ArchiveReader(file, name: name) { _ in if !goOn() { throw Stopped() } }
        var folders: [String: [Child]] = ["": []], known: Set<String> = [], before: Int64 = 0, room = ArchiveContents.mostNames
        /// False if there is something of that name already. Of two one is enough to see.
        func add(_ child: Child, _ path: String, to way: String) throws -> Bool {
            guard known.insert(path).inserted else { return false }
            room -= path.utf8.count
            guard room > 0 else { throw ArchiveTrouble.damaged }
            folders[way]!.append(child)
            if child.kind == .folder { folders[path] = [] }
            return true
        }
        while let item = try reader.next() {
            guard goOn() else { throw Stopped() }
            let size = item.kind == .file ? item.size ?? 0 : 0, start = before
            before = min(before.addingReportingOverflow(size).partialValue, .max / 2)
            // What can't be taken out either is not shown.
            guard !item.isFrame, item.noted == nil, item.path.utf8.count < MAXPATHLEN, let parts = ArchiveReader.Item.parts(item.path) else { continue }
            var way = ""
            // Many archives name only the files, not their folders.
            for part in parts.dropLast() where folders[way] != nil {
                let next = way.isEmpty ? part : way + "/" + part
                _ = try add(Child(name: part, kind: .folder), next, to: way)
                way = next
            }
            guard folders[way] != nil else { continue }
            let kind: Child.Kind = switch item.kind { case .file, .twin: .file; case .folder: .folder; case .link: .link; case .special: .special }
            let child = Child(name: parts.last!, kind: kind, size: size, mode: item.mode, modified: item.modified?.tv_sec ?? 0, created: item.created?.tv_sec ?? 0,
                              isSecret: item.isSecret, before: reader.isQuick ? 0 : start)
            let path = way.isEmpty ? child.name : way + "/" + child.name
            // A folder can be named after what is in it; only then its date is known.
            if try !add(child, path, to: way), kind == .folder, let i = folders[way]!.firstIndex(where: { $0.name == child.name && $0.kind == .folder && $0.modified == 0 }) { folders[way]![i] = child }
        }
        self.folders = folders
    }

    /// Nil if there is no such folder in it.
    public func children(of folder: String) -> [Child]? { folders[folder] }

    /// The beginning of one file, at most so many bytes. Nil if it isn't there.
    public static func read(_ path: String, from file: Int32, name: String, most: Int, goOn: @escaping () -> Bool) throws -> [UInt8]? {
        struct Enough: Error {}
        let reader = try ArchiveReader(file, name: name) { _ in if !goOn() { throw Stopped() } }
        while let item = try reader.next() {
            guard goOn() else { throw Stopped() }
            guard item.kind == .file, item.noted == nil, ArchiveReader.Item.parts(item.path)?.joined(separator: "/") == path else { continue }
            var bytes: [UInt8] = []
            do {
                try reader.read { piece, offset in
                    guard offset >= bytes.count, offset < most else { throw Enough() }
                    // What is left out in it is zeros.
                    bytes += [UInt8](repeating: 0, count: Int(offset) - bytes.count)
                    bytes += piece.prefix(most - bytes.count)
                    if bytes.count >= most { throw Enough() }
                }
            } catch is Enough {}
            return bytes
        }
        return nil
    }
}
