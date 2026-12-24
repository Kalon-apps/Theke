import Darwin

/// Goes through an archive from its beginning to its end. What it says is what stands there: nothing of it was checked,
/// neither names nor sizes.
public final class ArchiveReader {
    public struct Item: Sendable {
        /// `twin`: the same file as the one at that path.
        public enum Kind: Equatable, Sendable { case file, folder, link(String), twin(String), special }
        public let path: String
        public let kind: Kind
        /// Nil if it isn't said. That is no promise.
        public let size: Int64?
        /// The nine bits rwxrwxrwx.
        public let mode: UInt16
        public let modified: timespec?, created: timespec?
        /// Its content needs a password.
        public let isSecret: Bool
    }

    private let library: Library
    private let connection: Connection
    private let source: Source
    private let file: FileSource
    /// Whether one can go through all names without unpacking everything.
    public var isQuick: Bool { source.canSeek }
    /// Only packed, as "notes.txt.gz": there is no archive in it, but one file.
    private let single: String?
    private let isEmpty: Bool
    private var isSecret = false
    private let hasPassword: Bool

    /// `file` stays open and belongs to the caller. `onRead` is told of every piece that was read from it and can end everything by throwing.
    public init(_ file: Int32, name: String, password: String? = nil, onRead: @escaping (Int) throws -> Void = { _ in }) throws {
        guard let library = Library.shared else { throw ArchiveTrouble.unknownPacking }
        let whole = FileSource(file, onRead: onRead), head = whole.head()
        let packed = try head.starts(with: [0x1f, 0x8b]) ? GzipSource(whole) : UnpackedSource(library, whole)
        if packed == nil { _ = whole.seek(0, SEEK_SET) }
        whole.trouble = nil
        source = packed ?? whole
        (self.library, self.file, hasPassword) = (library, whole, password != nil)
        connection = try Connection(library, source)
        let archive = connection.archive
        single = packed == nil ? nil : ArchiveReader.unpackedName(name)
        // "disk.img.gz" is one file, whatever it looks like: many zeros would be an empty tar.
        if single == nil || !["gz", "bz2", "xz", "lzma", "lz", "z"].contains(name.split(separator: ".").last?.lowercased() ?? "") {
            for kind in ["zip_seekable", "7zip", "tar", "gnutar", "cpio", "xar", "cab", "lha", "rar", "rar5", "iso9660", "ar"] { _ = library.allow("read_support_format_" + kind, archive) }
        }
        if single != nil { _ = library.allow("read_support_format_raw", archive) }
        // What macOS notes beside a file is given like any other file; the one who takes it out joins the two.
        _ = library.setReadOptions(archive, "!mac-ext")
        if let password { _ = library.addPassword(archive, password) }
        // A zip without anything in it is only its end, which libarchive doesn't take for a zip.
        isEmpty = head.starts(with: [0x50, 0x4b, 5, 6])
        guard try isEmpty || connection.begin() else { throw unreadable() }
    }

    /// "notes.txt.gz" holds "notes.txt". Nil if it says that there is an archive in it.
    static func unpackedName(_ name: String) -> String? {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count > 1, !parts[0].isEmpty || parts.count > 2, let last = parts.last?.lowercased() else { return name }
        if ["tgz", "tbz", "tbz2", "txz", "tlz", "taz", "cpgz"].contains(last) || parts.count > 2 && ["tar", "cpio"].contains(parts[parts.count - 2].lowercased()) { return nil }
        return parts.dropLast().joined(separator: ".")
    }

    /// The next thing in it, nil at the end.
    public func next() throws -> Item? {
        if isEmpty { return nil }
        var entry: OpaquePointer?
        for _ in 0..<100 {
            let code = library.nextHeader(connection.archive, &entry)
            switch code {
            case Library.Code.end:
                // The sums at the end of a packed stream stand behind the last file.
                if !source.canSeek { try source.finish() }
                return nil
            case Library.Code.again: continue
            case Library.Code.ok, Library.Code.warning: if let entry { return item(entry) }
            default: break
            }
            throw library.format(connection.archive) == 0 ? unreadable() : connection.trouble()
        }
        throw ArchiveTrouble.damaged
    }

    /// The content of the last thing, piece by piece, each with its place in the file. What is left out between them is empty.
    public func read(_ take: (UnsafeRawBufferPointer, Int64) throws -> Void) throws {
        do { while let (bytes, offset) = try connection.data() { try take(bytes, offset) } } catch let trouble as ArchiveTrouble {
            // Now and then a wrong password looks right at first, and the content makes no sense.
            throw trouble == .damaged && isSecret && hasPassword ? .wrongPassword : trouble
        }
    }

    private func item(_ entry: OpaquePointer) -> Item {
        func text(_ get: Library.Text) -> String? { get(entry).map { OldNames.text(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self), count: strlen($0))) } }
        func time(_ has: Library.Ask, _ seconds: @convention(c) (OpaquePointer) -> Int, _ nano: @convention(c) (OpaquePointer) -> Int) -> timespec? {
            has(entry) == 0 ? nil : timespec(tv_sec: min(max(seconds(entry), -1 << 32), 1 << 34), tv_nsec: min(max(nano(entry), 0), 999_999_999))
        }
        let kind: Item.Kind
        if let twin = text(library.twin) { kind = .twin(twin) } else {
            switch mode_t(library.kind(entry)) {
            case S_IFREG, 0: kind = .file
            case S_IFDIR: kind = .folder
            case S_IFLNK: kind = .link(text(library.link) ?? "")
            default: kind = .special
            }
        }
        isSecret = library.isSecret(entry) != 0
        let size = library.hasSize(entry) != 0 ? library.size(entry) : -1
        return Item(path: library.format(connection.archive) == 0x90000 ? single ?? "" : text(library.path) ?? "", kind: kind, size: size < 0 ? nil : size, mode: library.mode(entry) & 0o777,
                    modified: time(library.hasModified, library.modified, library.modifiedNano), created: time(library.hasCreated, library.created, library.createdNano), isSecret: isSecret)
    }

    /// It has not begun like anything that is known.
    private func unreadable() -> Error {
        if let trouble = source.trouble ?? file.trouble { return trouble }
        let head = file.head()
        // zstd, lz4 and lzop.
        if [[0x28, 0xb5, 0x2f, 0xfd], [0x04, 0x22, 0x4d, 0x18], [0x89, 0x4c, 0x5a, 0x4f]].contains(where: { head.starts(with: $0) }) { return ArchiveTrouble.unknownPacking }
        let known: [[UInt8]] = [[0x50, 0x4b], [0x1f, 0x8b], [0x42, 0x5a, 0x68], [0xfd, 0x37, 0x7a], [0x37, 0x7a, 0xbc, 0xaf], [0x52, 0x61, 0x72, 0x21]]
        return known.contains { head.starts(with: $0) } ? ArchiveTrouble.damaged : .noArchive
    }
}
