import Darwin
import zlib

/// Where the bytes of an archive come from. `next` gives the next ones, none at the end.
class Source {
    /// Throwing an error through libarchive isn't possible, so it waits here.
    var trouble: Error?
    var canSeek: Bool { false }
    func next() throws -> UnsafeRawBufferPointer { fatalError() }
    func skip(_ count: Int64) -> Int64 { 0 }
    func seek(_ offset: Int64, _ from: Int32) -> Int64? { nil }

    /// Reads the rest, so that everything that is checked at the end was checked.
    func finish() throws { while try !next().isEmpty {} }
}

/// The file itself.
final class FileSource: Source {
    private let file: Int32
    private let size: Int64
    private var place: Int64 = 0
    private let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 256 * 1024, alignment: 4096)
    /// Told how much was read. May throw to end it.
    private let onRead: (Int) throws -> Void

    init(_ file: Int32, onRead: @escaping (Int) throws -> Void) {
        var s = stat()
        size = fstat(file, &s) == 0 ? Int64(s.st_size) : 0
        (self.file, self.onRead) = (file, onRead)
    }
    deinit { buffer.deallocate() }

    override var canSeek: Bool { true }
    override func next() throws -> UnsafeRawBufferPointer {
        while true {
            let count = pread(file, buffer.baseAddress, buffer.count, place)
            if count < 0 { if errno == EINTR { continue }; throw SystemError(errno) }
            try onRead(count)
            place += Int64(count)
            return UnsafeRawBufferPointer(rebasing: buffer[..<count])
        }
    }
    override func skip(_ count: Int64) -> Int64 {
        let step = max(0, min(count, size - place))
        place += step
        return step
    }
    override func seek(_ offset: Int64, _ from: Int32) -> Int64? {
        let start = from == SEEK_SET ? 0 : from == SEEK_CUR ? place : size
        let (new, isTooFar) = start.addingReportingOverflow(offset)
        guard !isTooFar, new >= 0 else { return nil }
        place = min(new, size)
        return place
    }
    /// The first bytes, wherever the reading is.
    func head() -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 8)
        return Array(bytes[..<max(0, pread(file, &bytes, 8, 0))])
    }
}
/// What macOS answered, by its number.
public struct SystemError: Error { public let number: Int32; init(_ number: Int32) { self.number = number } }

/// What was packed with gzip. libarchive would not look at the sum at its end, so damage would go by unseen.
final class GzipSource: Source {
    private let packed: Source
    private var stream = z_stream()
    private let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 256 * 1024, alignment: 4096)
    private var input = UnsafeRawBufferPointer(start: nil, count: 0)
    private enum State { case between, inside, over }
    private var state = State.between
    private var hasBegun = false

    init?(_ packed: Source) {
        self.packed = packed
        super.init()
        // 15 for the largest window, 16 more for the head and the end of gzip.
        guard inflateInit2_(&stream, 15 + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
    }
    deinit { inflateEnd(&stream); buffer.deallocate() }

    override func next() throws -> UnsafeRawBufferPointer {
        stream.next_out = buffer.baseAddress!.assumingMemoryBound(to: UInt8.self)
        stream.avail_out = UInt32(buffer.count)
        while state != .over, stream.avail_out > 0 {
            if input.isEmpty { input = try packed.next() }
            if input.isEmpty {
                guard state == .between, hasBegun else { throw ArchiveTrouble.damaged }
                state = .over
                break
            }
            if state == .between {
                // Several can follow each other. Anything else after the end, such as zeros of a tape, says nothing.
                guard input[0] == 0x1f || !hasBegun else { state = .over; try packed.finish(); break }
                if hasBegun { inflateReset(&stream) }
                (state, hasBegun) = (.inside, true)
            }
            stream.next_in = UnsafeMutablePointer(mutating: input.baseAddress!.assumingMemoryBound(to: UInt8.self))
            stream.avail_in = UInt32(input.count)
            let result = inflate(&stream, Z_NO_FLUSH)
            input = UnsafeRawBufferPointer(rebasing: input[(input.count - Int(stream.avail_in))...])
            switch result {
            case Z_STREAM_END: state = .between
            case Z_OK, Z_BUF_ERROR: break
            default: throw ArchiveTrouble.damaged
            }
        }
        return UnsafeRawBufferPointer(rebasing: buffer[..<(buffer.count - Int(stream.avail_out))])
    }
}

/// What was packed in one of the other ways, unpacked by libarchive as one long stream.
final class UnpackedSource: Source {
    private let reader: Connection
    private var place: Int64 = 0
    private static let zeros = [UInt8](repeating: 0, count: 64 * 1024)

    /// Nil if it isn't packed.
    init?(_ library: Library, _ packed: Source) throws {
        reader = try Connection(library, packed)
        for way in ["bzip2", "xz", "lzma", "compress", "lzip", "rpm", "gzip"] { _ = library.allow("read_support_filter_" + way, reader.archive) }
        _ = library.allow("read_support_format_raw", reader.archive)
        var entry: OpaquePointer?
        super.init()
        // Whatever goes wrong here: it isn't packed in a way that is known, or it is, and the reading says what is wrong.
        guard try reader.begin(), library.nextHeader(reader.archive, &entry) == Library.Code.ok, library.filterCount(reader.archive) > 1 else {
            if let trouble = packed.trouble { throw trouble }
            return nil
        }
    }
    override func next() throws -> UnsafeRawBufferPointer { try reader.data()?.bytes ?? UnsafeRawBufferPointer(start: nil, count: 0) }
}

/// An open reader of libarchive with the source it gets its bytes from.
final class Connection {
    let library: Library, archive: OpaquePointer, source: Source

    init(_ library: Library, _ source: Source) throws {
        guard let archive = library.newReader() else { throw SystemError(ENOMEM) }
        (self.library, self.archive, self.source) = (library, archive, source)
    }
    deinit { _ = library.freeReader(archive) }

    /// False if it is nothing that was allowed.
    func begin() throws -> Bool {
        _ = library.setClient(archive, Unmanaged.passUnretained(source).toOpaque())
        _ = library.onRead(archive) { _, client, place in
            let source = Unmanaged<Source>.fromOpaque(client!).takeUnretainedValue()
            guard source.trouble == nil else { return Int(Library.Code.fatal) }
            do {
                let bytes = try source.next()
                place.pointee = bytes.baseAddress
                return bytes.count
            } catch { source.trouble = error; return Int(Library.Code.fatal) }
        }
        if source.canSeek {
            _ = library.onSkip(archive) { _, client, count in Unmanaged<Source>.fromOpaque(client!).takeUnretainedValue().skip(count) }
            _ = library.onSeek(archive) { _, client, offset, from in Unmanaged<Source>.fromOpaque(client!).takeUnretainedValue().seek(offset, from) ?? Int64(Library.Code.fatal) }
        }
        let result = library.open(archive)
        if let trouble = source.trouble { throw trouble }
        return result == Library.Code.ok
    }

    /// The next piece of what is being read, nil at its end.
    func data() throws -> (bytes: UnsafeRawBufferPointer, offset: Int64)? {
        for _ in 0..<100 {
            var bytes: UnsafeRawPointer?, count = 0, offset: Int64 = 0
            let code = library.nextData(archive, &bytes, &count, &offset)
            if code == Library.Code.end { return nil }
            if code == Library.Code.again { continue }
            // A warning here means that size or sum are not what they should be.
            guard code == Library.Code.ok, count >= 0, offset >= 0 else { throw trouble() }
            if count > 0 { return (UnsafeRawBufferPointer(start: bytes, count: count), offset) }
        }
        throw ArchiveTrouble.damaged
    }

    /// What the last failure means.
    func trouble() -> Error {
        if let trouble = source.trouble { return trouble }
        let text = library.errorText(archive).map { String(cString: $0).lowercased() } ?? ""
        if text.contains("incorrect passphrase") { return ArchiveTrouble.wrongPassword }
        let isMissing = text.contains("unsupported") || text.contains("not supported") || text.contains("unavailable")
        // For 7z and rar macOS has no way to decrypt, and says so: no password would help.
        if isMissing, text.contains("encrypt") { return ArchiveTrouble.unknownPacking }
        if text.contains("passphrase") || text.contains("encrypt") { return ArchiveTrouble.needsPassword }
        if isMissing { return ArchiveTrouble.unknownPacking }
        return ArchiveTrouble.damaged
    }
}
