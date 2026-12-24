import Darwin

/// Makes an archive, one thing after the other.
public final class ArchiveWriter {
    public enum Packing: Sendable { case none, gzip, xz }
    private let library: Library
    private let archive: OpaquePointer
    private let entry: OpaquePointer
    private let write: (UnsafeRawBufferPointer) throws -> Void
    private var trouble: Error?
    private let isZip: Bool

    /// `write` gets the bytes of the archive. A zip packs each file by itself; `packing` is for the other kind, tar, which is packed as a whole.
    public init(isZip: Bool, packing: Packing = .none, write: @escaping (UnsafeRawBufferPointer) throws -> Void) throws {
        guard let library = Library.shared else { throw ArchiveTrouble.unknownPacking }
        guard let archive = library.newWriter() else { throw SystemError(ENOMEM) }
        guard let entry = library.newEntry() else { _ = library.freeWriter(archive); throw SystemError(ENOMEM) }
        (self.library, self.archive, self.entry, self.write, self.isZip) = (library, archive, entry, write, isZip)
        var isReady = library.allow(isZip ? "write_set_format_zip" : "write_set_format_pax", archive)
        switch packing {
        case .none: break
        case .gzip: isReady = library.allow("write_add_filter_gzip", archive) && isReady
        case .xz:
            isReady = library.allow("write_add_filter_xz", archive) && isReady
            // Each one more takes about 100 MB for the time it works.
            _ = library.setWriteOptions(archive, "xz:threads=4")
        }
        guard isReady else { throw ArchiveTrouble.unknownPacking }
        _ = library.setBlock(archive, 256 * 1024)
        // Nothing is added at the end to fill a block, as tapes need it.
        _ = library.setLastBlock(archive, 1)
        try check(library.openWriter(archive, Unmanaged.passUnretained(self).toOpaque(), nil, { _, client, bytes, count in
            let writer = Unmanaged<ArchiveWriter>.fromOpaque(client!).takeUnretainedValue()
            guard writer.trouble == nil else { return -1 }
            do { try writer.write(UnsafeRawBufferPointer(start: bytes, count: count)); return count } catch { writer.trouble = error; return -1 }
        }, nil))
    }
    deinit {
        library.freeEntry(entry)
        // An archive that isn't closed writes its end when it is let go.
        if trouble == nil { trouble = ArchiveTrouble.damaged }
        _ = library.freeWriter(archive)
    }

    /// `size` is the number of bytes that `data` will get.
    public func add(_ path: String, _ kind: ArchiveReader.Item.Kind, size: Int64 = 0, mode: UInt16, modified: timespec, created: timespec) throws {
        _ = library.clearEntry(entry)
        library.setPath(entry, path)
        switch kind {
        case .file, .twin, .special: library.setKind(entry, UInt32(S_IFREG))
        case .folder: library.setKind(entry, UInt32(S_IFDIR))
        case .link(let goal): library.setKind(entry, UInt32(S_IFLNK)); library.setLink(entry, goal)
        }
        library.setMode(entry, mode)
        library.setSize(entry, size)
        // A zip has room for the years from 1970 to 2106; the nearest date is better than one in another century.
        func fitting(_ t: timespec) -> timespec { isZip && (t.tv_sec < 0 || t.tv_sec > Int(UInt32.max)) ? timespec(tv_sec: t.tv_sec < 0 ? 0 : Int(UInt32.max), tv_nsec: 0) : t }
        let modified = fitting(modified), created = fitting(created)
        library.setModified(entry, modified.tv_sec, modified.tv_nsec)
        library.setCreated(entry, created.tv_sec, created.tv_nsec)
        try check(library.writeHeader(archive, entry))
    }
    public func data(_ bytes: UnsafeRawBufferPointer) throws {
        guard !bytes.isEmpty else { return }
        guard library.writeData(archive, bytes.baseAddress, bytes.count) == bytes.count else { throw trouble ?? SystemError(EIO) }
    }
    /// Nothing is whole before this.
    public func close() throws { try check(library.closeWriter(archive)) }

    private func check(_ code: Int32) throws { if code != Library.Code.ok { throw trouble ?? SystemError(EIO) } }
}
