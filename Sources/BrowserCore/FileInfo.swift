import CommonCrypto
import Darwin
import Foundation

/// What the info panel says about one or several items. Asks the disk, so never on the main thread. Links are not followed.
public struct FileInfo: Sendable {
    public enum HowMany: Sendable { case none, some, all }
    public private(set) var files = 0, folders = 0, links = 0
    /// Of the files.
    public private(set) var bytes: Int64 = 0
    /// Bits that all have, and bits that any has. Links have no permissions of their own.
    private var allBits: UInt16 = 0o777, anyBits: UInt16 = 0
    private var lockedCount = 0
    private var tagCounts: [String: (tag: Tag, count: Int)] = [:]
    /// Of the first item, or nil if others have another one.
    public private(set) var owner: String?, group: String?
    /// Only the owner may change permissions.
    public private(set) var isMine = true
    // For a single one.
    public private(set) var created: UInt32 = 0, changed: UInt32 = 0, added: UInt32 = 0, opened: UInt32 = 0
    public private(set) var goal: String?
    public private(set) var hasContent = false

    public var count: Int { files + folders + links }
    public var hasPermissions: Bool { files + folders > 0 }
    public func has(_ bit: UInt16) -> HowMany { allBits & bit != 0 ? .all : anyBits & bit != 0 ? .some : .none }
    public var locked: HowMany { lockedCount == 0 ? .none : lockedCount == count ? .all : .some }
    /// Those that all have come first.
    public var tags: [(tag: Tag, howMany: HowMany)] {
        tagCounts.values.sorted { ($1.count, $0.tag.name) < ($0.count, $1.tag.name) }.map { ($0.tag, $0.count == count ? .all : .some) }
    }

    /// Nil if it was stopped.
    public init?(_ paths: [String], goOn: () -> Bool = { true }) {
        var owners: Set<uid_t> = [], groups: Set<gid_t> = []
        for path in paths {
            guard goOn() else { return nil }
            Fence.check(path)
            var s = stat()
            guard lstat(path, &s) == 0 else { continue }
            let kind = s.st_mode & S_IFMT
            if kind == S_IFLNK { links += 1 } else {
                if kind == S_IFDIR { folders += 1 } else { files += 1; bytes += Int64(s.st_size) }
                allBits &= UInt16(s.st_mode & 0o777)
                anyBits |= UInt16(s.st_mode & 0o777)
            }
            if s.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE) != 0 { lockedCount += 1 }
            owners.insert(s.st_uid)
            groups.insert(s.st_gid)
            for tag in Set(Tag.of(path)) { tagCounts[tag.name, default: (tag, 0)].count += 1 }
            if paths.count == 1 { readDates(path, s) }
        }
        isMine = owners == [geteuid()]
        if owners.count == 1 { owner = getpwuid(owners.first!).map { String(cString: $0.pointee.pw_name) } }
        if groups.count == 1 { group = getgrgid(groups.first!).map { String(cString: $0.pointee.gr_name) } }
    }

    private mutating func readDates(_ path: String, _ s: stat) {
        (created, changed) = (UInt32(clamping: s.st_birthtimespec.tv_sec), UInt32(clamping: s.st_mtimespec.tv_sec))
        hasContent = s.st_mode & S_IFMT == S_IFREG && s.st_flags & UInt32(SF_DATALESS) == 0
        if s.st_mode & S_IFMT == S_IFLNK { goal = try? FileManager.default.destinationOfSymbolicLink(atPath: path) }
        var list = attrlist(), answer = (UInt32(0), timespec())
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_ADDEDTIME)
        // The answer has no gap between its length and the time.
        withUnsafeMutableBytes(of: &answer) { if getattrlist(path, &list, $0.baseAddress!, $0.count, UInt32(FSOPT_NOFOLLOW)) == 0 { added = UInt32(clamping: $0.loadUnaligned(fromByteOffset: 4, as: Int.self)) } }
        // macOS notes at a file when somebody opened it last.
        if let note = Tag.note("com.apple.lastuseddate#PS", at: path), note.count >= 8 { opened = UInt32(clamping: note.withUnsafeBytes { $0.loadUnaligned(as: Int.self) }) }
    }
}

/// The SHA-256 of a file, to compare it with the one that a web page names.
public enum Checksum {
    /// Nil if it was stopped or the file can't be read. `progress` goes from 0 to 1.
    public static func of(_ path: String, goOn: () -> Bool = { true }, progress: (Double) -> Void = { _ in }) -> String? {
        Fence.check(path)
        let file = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var s = stat()
        guard fstat(file, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
        // What was read is not kept in memory: nobody asks for it again.
        _ = fcntl(file, F_NOCACHE, 1)
        let size = 1 << 20, buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 4096)
        defer { buffer.deallocate() }
        var state = CC_SHA256_CTX(), done: Int64 = 0
        CC_SHA256_Init(&state)
        while true {
            guard goOn() else { return nil }
            let count = read(file, buffer, size)
            if count < 0 { return nil }
            if count == 0 { break }
            CC_SHA256_Update(&state, buffer, CC_LONG(count))
            done += Int64(count)
            progress(min(1, Double(done) / Double(max(1, s.st_size))))
        }
        var sum = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        CC_SHA256_Final(&sum, &state)
        return sum.map { String(format: "%02x", $0) }.joined()
    }
    /// Whether a text names this sum. Nil if there is none in it at all.
    public static func isNamed(_ sum: String, in text: String) -> Bool? {
        let all = text.lowercased().split { !$0.isHexDigit }.filter { $0.count == 64 }
        return all.isEmpty ? nil : all.contains { String($0) == sum }
    }
}
