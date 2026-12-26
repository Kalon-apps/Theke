import Darwin
import Foundation

extension timespec {
    /// In nanoseconds since 1970. A date before 1677 or after 2262 counts as the first or last that fits.
    var nanoseconds: Int64 { min(max(Int64(tv_sec), -9_223_372_036), 9_223_372_035) * 1_000_000_000 + Int64(tv_nsec) }
}

/// What an item is, as far as it matters here. Links are never followed.
public struct Facts: Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case file, folder, link, special }
    public let kind: Kind
    public let size: Int64
    /// What it takes on the disk. Less than its size if it has holes.
    let room: Int64
    /// In nanoseconds since 1970.
    public let modified: Int64
    let number: UInt64
    let device: Int32
    let flags: UInt32
    let mode: UInt16
    let created: timespec
    let changed: timespec

    init(_ s: stat) {
        switch s.st_mode & S_IFMT {
        case S_IFREG: kind = .file
        case S_IFDIR: kind = .folder
        case S_IFLNK: kind = .link
        default: kind = .special
        }
        size = Int64(s.st_size)
        room = s.st_flags & UInt32(UF_COMPRESSED) != 0 ? size : min(size, Int64(s.st_blocks) * 512)
        modified = s.st_mtimespec.nanoseconds
        (number, device, flags, mode, owner) = (s.st_ino, s.st_dev, s.st_flags, s.st_mode & 0o7777, s.st_uid)
        (created, changed) = (s.st_birthtimespec, s.st_mtimespec)
    }
    static let locks = UInt32(UF_IMMUTABLE | UF_APPEND)
    let owner: UInt32
    var isOwn: Bool { owner == geteuid() }
    /// A part of macOS, which not even the administrator may take away.
    var isRestricted: Bool { flags & UInt32(SF_RESTRICTED | SF_NOUNLINK) != 0 }
    /// Only the administrator, or nobody, may change that.
    var isSealed: Bool { isRestricted || flags & UInt32(SF_IMMUTABLE | SF_APPEND) != 0 }
    /// Things may only be added to it. Only a command in the Terminal does that, and it is left as it is.
    var isAppendOnly: Bool { flags & UInt32(UF_APPEND) != 0 }
    var isLocked: Bool { flags & (Facts.locks | UInt32(SF_IMMUTABLE | SF_APPEND)) != 0 }
    func isSameItem(as other: Facts) -> Bool { number == other.number && device == other.device }
    public static func == (a: Facts, b: Facts) -> Bool { a.isSameItem(as: b) && a.kind == b.kind && a.size == b.size && a.modified == b.modified }
}

/// An open folder. Everything is done by a name in an open folder, so that nobody can lead us elsewhere by changing a link on the way.
final class Folder {
    let descriptor: Int32
    private let given: String
    /// Where it is now. Someone may have moved it since it was opened.
    var path: String { Folder.path(of: descriptor) ?? given }

    init(_ path: String) throws {
        descriptor = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard descriptor >= 0 else { throw Trouble(errno) }
        given = path
        if let root = Folder.onlyInside, !(self.path + "/").hasPrefix(root + "/") { fatalError("A test wanted to leave its folder: \(path)") }
    }
    /// Tests name the folder that they may not leave.
    private static let onlyInside = ProcessInfo.processInfo.environment["BROWSER_TEST_ROOT"].flatMap { open($0, O_RDONLY | O_DIRECTORY | O_CLOEXEC) }.flatMap { file in
        defer { close(file) }
        return path(of: file)
    }
    /// A folder in this one; a link in its place is refused.
    init(_ name: String, in parent: Folder) throws {
        descriptor = openat(parent.descriptor, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw Trouble(errno) }
        given = parent.path(name)
    }
    init(up folder: Folder) throws {
        // Some may be entered but not read.
        descriptor = openat(folder.descriptor, "..", O_SEARCH | O_CLOEXEC)
        guard descriptor >= 0 else { throw Trouble(errno) }
        given = "/"
    }
    /// The nearest folder above a path that is there.
    convenience init(nearest path: String) throws {
        var here = path
        while here != "/" {
            here = (here as NSString).deletingLastPathComponent
            if let found = try? Folder(here) { try self.init(found.path); return }
        }
        throw Trouble.notThere
    }
    deinit { close(descriptor) }

    static func path(of descriptor: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) + 1)
        return fcntl(descriptor, F_GETPATH, &buffer) == 0 ? String(cString: buffer) : nil
    }

    func path(_ name: String) -> String { let path = path; return path == "/" ? "/" + name : path + "/" + name }
    /// Where the item with that number is on the same disk.
    func path(ofItem number: UInt64) -> String? {
        var s = statfs(), buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) + 1)
        return fstatfs(descriptor, &s) == 0 && fsgetpath(&buffer, buffer.count, &s.f_fsid, number) > 0 ? String(cString: buffer) : nil
    }

    func facts(_ name: String) throws -> Facts? {
        var s = stat()
        if fstatat(descriptor, name, &s, AT_SYMLINK_NOFOLLOW) == 0 { return Facts(s) }
        if errno == ENOENT { return nil }
        throw Trouble(errno)
    }
    func facts(orNil name: String) -> Facts? { (try? facts(name)) ?? nil }
    var facts: Facts? { var s = stat(); return fstat(descriptor, &s) == 0 ? Facts(s) : nil }
    var number: UInt64 { facts?.number ?? 0 }

    /// The name as it stands on the disk. It may be spelled in another way than the one asked for, as "ä" in one letter or in two.
    func stored(_ name: String) -> String {
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_NAME)
        return withUnsafeTemporaryAllocation(byteCount: 1024, alignment: 8) { buffer in
            guard getattrlistat(descriptor, name, &list, buffer.baseAddress!, buffer.count, UInt(FSOPT_NOFOLLOW)) == 0 else { return name }
            // The length of all, then where the name begins, counted from there.
            let start = 4 + Int(buffer.loadUnaligned(fromByteOffset: 4, as: Int32.self))
            return String(cString: buffer.baseAddress!.advanced(by: start).assumingMemoryBound(to: CChar.self))
        }
    }

    /// Where a link leads, letter by letter as it stands there.
    func goal(ofLink name: String) throws -> [CChar] {
        var goal = [CChar](repeating: 0, count: Int(MAXPATHLEN) + 1)
        guard readlinkat(descriptor, name, &goal, Int(MAXPATHLEN)) >= 0 else { throw Trouble(errno) }
        return goal
    }

    /// Which disk it is on, also after the disk was away. A folder without its disk looks like an empty folder.
    var volume: String {
        var s = statfs(), list = attrlist(), answer = (UInt32(0), uuid_t(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        guard fstatfs(descriptor, &s) == 0 else { return "" }
        let mount = withUnsafeBytes(of: s.f_mntonname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_UUID)
        return getattrlist(mount, &list, &answer, MemoryLayout.size(ofValue: answer), 0) == 0 ? UUID(uuid: answer.1).uuidString : mount
    }

    /// The names of the items in it. Disks that have no place for tags and other marks keep them in a file "._name" beside each item; those are part of it.
    /// But a file of such a name can also be somebody's own.
    func items() throws -> [String] {
        let all = try names()
        guard all.contains(where: { $0.hasPrefix("._") }), !can(1, VOL_CAP_INT_EXTENDED_ATTR) else { return all }
        let known = Set(all)
        return all.filter { !($0.hasPrefix("._") && known.contains(String($0.dropFirst(2))) && isNotes($0)) }
    }
    /// Whether macOS wrote that file, by the way it begins.
    func isNotes(_ name: String) -> Bool {
        let file = openat(descriptor, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return false }
        defer { close(file) }
        var start = [UInt8](repeating: 0, count: 8)
        return read(file, &start, 8) == 8 && start == [0, 5, 0x16, 7, 0, 2, 0, 0]
    }
    /// Asks the disk for one of its abilities.
    func can(_ group: Int, _ ability: Int32) -> Bool {
        var list = attrlist(), answer = (UInt32(0), vol_capabilities_attr_t()), s = statfs()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_CAPABILITIES)
        guard fstatfs(descriptor, &s) == 0 else { return false }
        let mount = withUnsafeBytes(of: s.f_mntonname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        guard getattrlist(mount, &list, &answer, MemoryLayout.size(ofValue: answer), 0) == 0 else { return false }
        let has = group == 0 ? answer.1.capabilities.0 & answer.1.valid.0 : answer.1.capabilities.1 & answer.1.valid.1
        return has & UInt32(ability) != 0
    }

    /// The names in it, as they are now.
    func names() throws -> [String] {
        let copy = openat(descriptor, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard copy >= 0, let stream = fdopendir(copy) else { let e = errno; if copy >= 0 { close(copy) }; throw Trouble(e) }
        defer { closedir(stream) }
        var all: [String] = []
        errno = 0
        while let entry = readdir(stream) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) } }
            if name != ".", name != ".." { all.append(name) }
            errno = 0
        }
        if errno != 0 { throw Trouble(errno) }
        return all
    }
}

/// All calls that change something on a disk. Nothing else in the program has any, apart from `OwnFiles` for the program's own files.
final class Hand: @unchecked Sendable {
    /// Asked for every path before it is touched.
    let mayTouch: @Sendable (String) -> Bool
    /// Tests end the program here, before each change.
    var beforeChange: (@Sendable (String) -> Void)?
    /// Told before an empty item is made that holds a name: its path, and that of the item that shall have the name.
    var onHolding: ((String, String) throws -> Void)?

    /// Moves and deletes what macOS lets only the administrator touch, while a change with such items is under way.
    var administrator: Administrator?
    /// Tests say here which items belong to somebody else, since they can't make any. Without the administrator those are refused, as macOS does.
    var isForeign: ((Facts) -> Bool)?
    /// The user has said yes to deleting also what nobody may delete.
    var mayUnprotect = false
    /// The way down to the item that ended the last work on a whole folder.
    var culprit: [String] = []

    /// What a small archive may at most turn into. Tests take less.
    var mostFromSmall: Int64 = 16 << 30

    init(mayTouch: @escaping @Sendable (String) -> Bool) { self.mayTouch = mayTouch }

    /// Goes around the work on each item in a folder, so that the one that fails can be named.
    func naming(_ name: String, _ work: () throws -> Void) throws { do { try work() } catch { culprit.insert(name, at: 0); throw error } }

    func check(_ folder: Folder, _ name: String, _ what: String) throws {
        guard Names.isPossible(name) else { throw Trouble.badName }
        guard mayTouch(folder.path(name)) else { throw Trouble.forbidden }
        beforeChange?(what)
    }
    private func succeed(_ result: Int32) throws { if result != 0 { throw Trouble(errno) } }

    /// The owner of a folder that can only be read may still move it. For that moment it can be written to.
    private func loosening(_ items: [(Folder, String)], _ goals: [(Folder, String)], _ work: () -> Int32) -> Int32 {
        if work() == 0 { return 0 }
        guard errno == EACCES else { return -1 }
        var loose: [(Int, mode_t)] = []
        for (i, item) in items.enumerated() {
            guard let facts = try? item.0.facts(item.1), facts.kind == .folder, facts.mode & 0o200 == 0, fchmodat(item.0.descriptor, item.1, mode_t(facts.mode) | 0o700, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
            loose.append((i, mode_t(facts.mode)))
        }
        guard !loose.isEmpty else { errno = EACCES; return -1 }
        let result = work(), number = errno
        for (i, mode) in loose { let now = result == 0 ? goals[i] : items[i]; fchmodat(now.0.descriptor, now.1, mode, AT_SYMLINK_NOFOLLOW) }
        errno = number
        return result
    }

    // MARK: Renaming

    /// Moves an item on the same disk. If the name is taken, nothing happens and it says so.
    func relocate(_ from: Folder, _ name: String, to: Folder, _ new: String) throws {
        try check(from, name, "rename")
        try check(to, new, "rename")
        if let facts = try foreign(name, in: from) { return try administrator!.move(from, name, facts, to: to, new) }
        if loosening([(from, name)], [(to, new)], { renameatx_np(from.descriptor, name, to.descriptor, new, UInt32(RENAME_EXCL)) }) == 0 { return }
        let number = errno
        switch number {
        case ENOTSUP, EINVAL, EEXIST:
            // Only upper and lower case, or the spelling of an accent, differ: the name is taken by the item itself.
            guard let one = from.facts, let two = to.facts, one.isSameItem(as: two), !name.utf8.elementsEqual(new.utf8), let a = try from.facts(name), let b = try to.facts(new), a.isSameItem(as: b),
                  try !from.names().contains(where: { $0.utf8.elementsEqual(new.utf8) }) else {
                if number == EEXIST { throw Trouble.taken }
                return try renameByReserving(from, name, to, new)
            }
            try succeed(renameat(from.descriptor, name, to.descriptor, new))
        case EPERM where (try? from.facts(name))?.isLocked == true: throw Trouble.locked
        default: throw Trouble(number)
        }
    }

    /// What it is, if only the administrator may move it and does so now.
    private func foreign(_ name: String, in folder: Folder) throws -> Facts? {
        guard administrator != nil || isForeign != nil, let facts = try folder.facts(name) else { return nil }
        if administrator?.has(facts) == true { return facts }
        if isForeign?(facts) == true { throw Trouble.noPermission }
        return nil
    }
    func removeAsAdministrator(_ name: String, in folder: Folder, _ facts: Facts) throws {
        try check(folder, name, "remove")
        guard let administrator, administrator.has(facts) else { throw Trouble.notYours }
        try administrator.remove(name, in: folder, facts)
    }

    /// For disks that can't refuse a taken name, such as some network disks: an empty item holds the name first.
    func renameByReserving(_ from: Folder, _ name: String, _ to: Folder, _ new: String) throws {
        guard let facts = try from.facts(name) else { throw Trouble.notThere }
        // Seen before it is noted that the name is held. What has it now could be empty as well, and would be taken for ours after a crash.
        guard try to.facts(new) == nil else { throw Trouble.taken }
        try onHolding?(to.path(new), from.path(name))
        if facts.kind == .folder { try succeed(mkdirat(to.descriptor, new, 0o700)) } else {
            let held = openat(to.descriptor, new, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard held >= 0 else { throw Trouble(errno) }
            close(held)
        }
        let holder = try to.facts(new)
        beforeChange?("held")
        // Another program may have written into it. A folder with something in it can't be written over anyway.
        guard let now = try to.facts(new), now == holder, now.kind == .folder || now.size == 0 else { throw Trouble.taken }
        guard renameat(from.descriptor, name, to.descriptor, new) == 0 else {
            let number = errno
            if now.kind == .folder { _ = unlinkat(to.descriptor, new, AT_REMOVEDIR) } else if try to.facts(new) == holder { _ = unlinkat(to.descriptor, new, 0) }
            throw number == ENOTEMPTY || number == EEXIST ? Trouble.taken : Trouble(number)
        }
    }

    /// The program ended before the real item could take the name.
    func removeHolder(_ name: String, in folder: Folder) throws {
        guard let facts = try folder.facts(name), facts.kind == .folder || facts.kind == .file && facts.size == 0 else { return }
        try check(folder, name, "remove")
        // A folder that isn't empty stays.
        if unlinkat(folder.descriptor, name, facts.kind == .folder ? AT_REMOVEDIR : 0) != 0, errno != ENOTEMPTY { throw Trouble(errno) }
    }

    /// Two items change places in one step, so that there is no moment without one of them.
    func swap(_ a: Folder, _ name: String, with b: Folder, _ other: String) throws {
        try check(a, name, "swap")
        try check(b, other, "swap")
        guard loosening([(a, name), (b, other)], [(b, other), (a, name)], { renameatx_np(a.descriptor, name, b.descriptor, other, UInt32(RENAME_SWAP)) }) != 0 else { return }
        if errno == ENOTSUP || errno == EINVAL { throw Trouble.cannotReplace }
        throw Trouble(errno)
    }

    // MARK: Making

    func makeFolder(_ name: String, in folder: Folder, mode: mode_t = 0o777) throws {
        try check(folder, name, "folder")
        try succeed(mkdirat(folder.descriptor, name, mode))
    }
    func makeFile(_ name: String, in folder: Folder) throws {
        try check(folder, name, "file")
        let file = openat(folder.descriptor, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o666)
        guard file >= 0 else { throw Trouble(errno) }
        close(file)
    }

    /// Made and changed now.
    func stamp(_ name: String, in folder: Folder) throws {
        try check(folder, name, "date")
        var now = timespec()
        clock_gettime(CLOCK_REALTIME, &now)
        var list = attrlist(), dates = [now, now]
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_CRTIME | ATTR_CMN_MODTIME)
        // Disks that can't keep a date of making keep the other.
        try dates.withUnsafeMutableBytes { bytes in
            if setattrlistat(folder.descriptor, name, &list, bytes.baseAddress!, bytes.count, UInt32(FSOPT_NOFOLLOW)) != 0, errno != ENOTSUP, errno != EINVAL { throw Trouble(errno) }
        }
    }

    func setFlags(_ name: String, in folder: Folder, _ flags: UInt32) throws {
        try check(folder, name, "flags")
        var list = attrlist(), value = flags
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_FLAGS)
        try succeed(setattrlistat(folder.descriptor, name, &list, &value, 4, UInt32(FSOPT_NOFOLLOW)))
    }

    func setMode(_ name: String, in folder: Folder, _ mode: UInt16) throws {
        try check(folder, name, "mode")
        try succeed(fchmodat(folder.descriptor, name, mode_t(mode), AT_SYMLINK_NOFOLLOW))
    }

    /// Opens the item itself, also a link.
    func openItself(_ name: String, in folder: Folder) throws -> Int32 {
        let file = openat(folder.descriptor, name, O_RDONLY | O_SYMLINK | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { throw Trouble(errno) }
        return file
    }
    /// What is noted at a file under that name; empty if nothing is.
    private func note(_ name: String, at file: Int32) throws -> Data {
        let size = fgetxattr(file, name, nil, 0, 0, 0)
        if size < 0 { if errno == ENOATTR || errno == ENOTSUP { return Data() }; throw Trouble(errno) }
        var bytes = [UInt8](repeating: 0, count: size)
        guard fgetxattr(file, name, &bytes, size, 0, 0) == size else { throw Trouble.changedMeanwhile }
        return Data(bytes)
    }
    private func set(_ note: Data, _ name: String, at file: Int32) throws {
        let result = note.isEmpty ? fremovexattr(file, name, 0) : note.withUnsafeBytes { fsetxattr(file, name, $0.baseAddress, note.count, 0, 0) }
        if result != 0, errno != ENOATTR { throw errno == ENOTSUP ? Trouble.notKept : Trouble(errno) }
    }

    func marks(_ name: String, in folder: Folder, withTags: Bool, withAccess: Bool = false) throws -> Marks {
        guard let facts = try folder.facts(name) else { throw Trouble.notThere }
        var marks = Marks(mode: facts.mode, isLocked: facts.flags & Marks.lock != 0)
        if withAccess { marks.acl = try accessList(name, in: folder) }
        guard withTags else { return marks }
        let file = try openItself(name, in: folder)
        defer { close(file) }
        marks.tags = try note(Marks.tagNote, at: file)
        marks.color = try Marks.color(inInfo: note(Marks.infoNote, at: file))
        return marks
    }
    func setTags(_ name: String, in folder: Folder, _ tags: Data) throws {
        try check(folder, name, "tags")
        let file = try openItself(name, in: folder)
        defer { close(file) }
        try set(tags, Marks.tagNote, at: file)
    }
    /// The colour is a part of what the Finder notes; the rest of that stays.
    func setColor(_ name: String, in folder: Folder, _ color: UInt8) throws {
        try check(folder, name, "color")
        let file = try openItself(name, in: folder)
        defer { close(file) }
        try set(Marks.info(note(Marks.infoNote, at: file), withColor: color), Marks.infoNote, at: file)
    }

    // MARK: Removing for good

    /// Asked for a file by its path in the item, and by its place now.
    typealias Known = (_ path: String, _ folder: Folder, _ name: String) throws -> Bool

    func removeEmpty(_ name: String, in folder: Folder) throws {
        try check(folder, name, "remove")
        try succeed(unlinkat(folder.descriptor, name, AT_REMOVEDIR))
    }
    /// Removes an item with everything in it. `force` is for our own half-made copies, which may hold locked files.
    /// It never goes on to another disk that is mounted inside.
    /// `each` is called after every item and can end it there. So does a file that `isKnown` says no to: somebody has written something new.
    func remove(_ name: String, in folder: Folder, force: Bool = false, path: String = "", isKnown: Known? = nil, each: () throws -> Void = {}) throws {
        try naming(name) {
            guard let facts = try folder.facts(name) else { throw Trouble.notThere }
            if isForeign?(facts) == true { throw Trouble.noPermission }
            if facts.isLocked { if force { try? setFlags(name, in: folder, facts.flags & ~Facts.locks) } else { throw Trouble.locked } }
            if facts.kind == .folder {
                guard facts.device == folder.facts?.device else { throw Trouble.forbidden }
                if force, facts.mode & 0o700 != 0o700 { try check(folder, name, "mode"); fchmodat(folder.descriptor, name, 0o700, AT_SYMLINK_NOFOLLOW) }
                let inside = try Folder(name, in: folder)
                // Some go by themselves, as the "._" files of other systems.
                for child in try inside.names() where try inside.facts(child) != nil { try remove(child, in: inside, force: force, path: path + "/" + child, isKnown: isKnown, each: each) }
            }
            try check(folder, name, "remove")
            if let isKnown, facts.kind == .file, name != ".DS_Store", try !isKnown(path, folder, name) { throw Trouble.changedMeanwhile }
            let how = facts.kind == .folder ? AT_REMOVEDIR : 0
            if unlinkat(folder.descriptor, name, how) != 0 {
                let number = errno
                // It says so itself, or the folder it is in.
                guard force, mayUnprotect, number == EACCES, try unprotect(name, in: folder) || unprotect(Worker.split(folder.path).name, in: Folder(up: folder), "delete_child") else { throw Trouble(number) }
                try succeed(unlinkat(folder.descriptor, name, how))
            }
            try each()
        }
    }
}
