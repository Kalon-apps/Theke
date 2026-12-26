import Darwin
import Foundation

/// What is told while something long is done. Used on the worker's thread only.
final class Course {
    /// Bytes, and one more for each item, so that many small files count too.
    var total: Int64 = 0
    var done: Int64 = 0
    var name = ""
    /// Set for a move to another disk: each file is written out before the original goes.
    var isCareful = false
    /// Bytes were written, so that they should leave the memory before the end is noted.
    var hasWritten = false
    /// The copy of something that is locked is not locked, unless it takes the place of the original.
    var dropsLocks = false
    let goOn: () -> Bool
    let tell: (Course) -> Void
    private var told = DispatchTime.now()

    init(goOn: @escaping () -> Bool = { true }, tell: @escaping (Course) -> Void = { _ in }) { (self.goOn, self.tell) = (goOn, tell) }

    func add(_ amount: Int64) throws {
        done += amount
        guard goOn() else { throw Trouble.stopped }
        let now = DispatchTime.now()
        if now.uptimeNanoseconds - told.uptimeNanoseconds > 80_000_000 { told = now; tell(self) }
    }
}

extension Hand {
    // MARK: Copying

    /// Copies an item with everything in it to a name that is free. Nothing is left out silently: what can't be copied ends the copy.
    func copy(_ from: Folder, _ name: String, to: Folder, _ new: String, _ course: Course) throws {
        try naming(name) {
            guard let facts = try from.facts(name) else { throw Trouble.notThere }
            course.name = name
            try course.add(1)
            switch facts.kind {
            case .file: try copyFile(from, name, facts, to: to, new, course)
            case .folder: try copyFolder(from, name, facts, to: to, new, course)
            case .link: try copyLink(from, name, facts, to: to, new)
            case .special: throw Trouble.special(name)
            }
        }
    }

    private func copyFile(_ from: Folder, _ name: String, _ facts: Facts, to: Folder, _ new: String, _ course: Course) throws {
        let source = openat(from.descriptor, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard source >= 0 else { throw Trouble(errno) }
        defer { close(source) }
        guard now(source) == facts else { throw Trouble.changedMeanwhile }
        try check(to, new, "copy")
        // On the same disk both share the same blocks until one of them is changed, which takes no time and no room.
        if fclonefileat(source, to.descriptor, new, 0) == 0 {
            guard now(source) == facts else { throw Trouble.changedMeanwhile }
            if course.dropsLocks, facts.flags & Facts.locks != 0 { try setFlags(new, in: to, facts.flags & ~Facts.locks) }
            return try course.add(facts.size)
        }
        func refused(_ number: Int32) -> Trouble { number == EEXIST && new.hasPrefix("._") && !to.can(1, VOL_CAP_INT_EXTENDED_ATTR) ? .nameOfMarks : Trouble(number) }
        guard [ENOTSUP, EXDEV, EINVAL].contains(errno) else { throw refused(errno) }

        let target = openat(to.descriptor, new, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard target >= 0 else { throw refused(errno) }
        defer { close(target) }
        course.hasWritten = true
        try copyBytes(source, target, facts, hasHoles: facts.room < facts.size && facts.flags & UInt32(UF_COMPRESSED) == 0 && to.can(0, VOL_CAP_FMT_SPARSE_FILES), course)
        try copyMarks(source, target, facts, course)
        guard now(source) == facts else { throw Trouble.changedMeanwhile }
        if course.isCareful { beforeChange?("sync"); if fsync(target) != 0 { throw Trouble(errno) } }
    }
    func now(_ file: Int32) -> Facts? { var s = stat(); return fstat(file, &s) == 0 ? Facts(s) : nil }

    private func copyBytes(_ source: Int32, _ target: Int32, _ facts: Facts, hasHoles: Bool, _ course: Course) throws {
        let size = 1 << 20
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 4096)
        defer { buffer.deallocate() }
        while true {
            let count = read(source, buffer, size)
            if count == 0 { if hasHoles, ftruncate(target, facts.size) != 0 { throw Trouble(errno) }; return }
            guard count > 0 else { if errno == EINTR { continue }; throw Trouble(errno) }
            beforeChange?("write")
            // Holes are left out again.
            if hasHoles, buffer.load(as: UInt8.self) == 0, memcmp(buffer, buffer + 1, count - 1) == 0 {
                lseek(target, off_t(count), SEEK_CUR)
                try course.add(Int64(count))
                continue
            }
            var written = 0
            while written < count {
                let n = write(target, buffer + written, count - written)
                if n < 0 { if errno == EINTR { continue }; throw Trouble(errno) }
                written += n
            }
            try course.add(Int64(count))
        }
    }

    /// Extended attributes such as tags, the mode, dates and flags. Access lists are not copied: they belong to the place, not to the item. Disks such as exFAT don't have all of them, which is no reason to fail.
    private func copyMarks(_ source: Int32, _ target: Int32, _ facts: Facts, _ course: Course) throws {
        // The number of COPYFILE_XATTR.
        if fcopyfile(source, target, nil, copyfile_flags_t(1 << 2)) != 0, [ENOSPC, EIO, EDQUOT, ENXIO].contains(errno) { throw Trouble(errno) }
        fchmod(target, facts.mode)
        setDates(facts.created, facts.changed) { fsetattrlist(target, $0, $1, $2, 0) }
        let flags = facts.flags & (UInt32(UF_HIDDEN | UF_NODUMP) | (course.dropsLocks ? 0 : Facts.locks))
        if flags != 0 { fchflags(target, flags) }
    }
    func setDates(_ created: timespec, _ changed: timespec, _ set: (UnsafeMutableRawPointer, UnsafeMutableRawPointer, Int) -> Int32) {
        var list = attrlist(), dates = [created, changed]
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_CRTIME | ATTR_CMN_MODTIME)
        _ = withUnsafeMutablePointer(to: &list) { l in dates.withUnsafeMutableBytes { set(l, $0.baseAddress!, $0.count) } }
    }

    private func copyFolder(_ from: Folder, _ name: String, _ facts: Facts, to: Folder, _ new: String, _ course: Course) throws {
        let source = try Folder(name, in: from)
        guard source.facts?.isSameItem(as: facts) == true else { throw Trouble.changedMeanwhile }
        try makeFolder(new, in: to, mode: 0o700)
        let target = try Folder(new, in: to)
        for child in try source.items() { try copy(source, child, to: target, child, course) }
        try copyMarks(source.descriptor, target.descriptor, facts, course)
    }

    private func copyLink(_ from: Folder, _ name: String, _ facts: Facts, to: Folder, _ new: String) throws {
        try check(to, new, "link")
        if clonefileat(from.descriptor, name, to.descriptor, new, UInt32(CLONE_NOFOLLOW)) == 0 { return }
        guard symlinkat(try from.goal(ofLink: name), to.descriptor, new) == 0 else { throw Trouble(errno) }
        setDates(facts.created, facts.changed) { setattrlistat(to.descriptor, new, $0, $1, $2, UInt32(FSOPT_NOFOLLOW)) }
    }

    /// Everything written so far leaves the memory of the disk itself.
    func writeOut(_ folder: Folder) throws {
        beforeChange?("write out")
        if fcntl(folder.descriptor, F_FULLFSYNC) != 0, fsync(folder.descriptor) != 0 { throw Trouble(errno) }
    }

    // MARK: Comparing

    /// Reads both and throws at the first difference. `b` is read from the disk and not from memory.
    /// `isExact`: `b` may not have marks either that `a` has not, such as a tag it got later.
    func compare(_ a: Folder, _ name: String, _ b: Folder, _ other: String, _ course: Course, isExact: Bool = false) throws {
        try naming(name) {
            guard let x = try a.facts(name), let y = try b.facts(other), x.kind == y.kind else { throw Trouble.differs }
            try course.add(1)
            switch x.kind {
            case .special: throw Trouble.differs
            case .link:
                guard try a.goal(ofLink: name) == b.goal(ofLink: other) else { throw Trouble.differs }
            case .folder:
                let one = try Folder(name, in: a), two = try Folder(other, in: b), names = try one.items()
                try compareMarks(one.descriptor, two.descriptor, isExact)
                for child in names { try compare(one, child, two, child, course, isExact: isExact) }
                guard try two.items().count == names.count else { throw Trouble.differs }
            case .file:
                guard x.size == y.size else { throw Trouble.differs }
                let one = openat(a.descriptor, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC), two = openat(b.descriptor, other, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
                defer { if one >= 0 { close(one) }; if two >= 0 { close(two) } }
                guard one >= 0, two >= 0 else { throw Trouble(errno) }
                _ = fcntl(two, F_NOCACHE, 1)
                let size = 1 << 20
                let p = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 4096), q = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 4096)
                defer { p.deallocate(); q.deallocate() }
                var place: off_t = 0
                while place < x.size {
                    let wanted = Int(min(Int64(size), x.size - place))
                    try fill(one, p, wanted, place)
                    try fill(two, q, wanted, place)
                    guard memcmp(p, q, wanted) == 0 else { throw Trouble.differs }
                    place += off_t(wanted)
                    try course.add(Int64(wanted))
                }
                try compareMarks(one, two, isExact)
                guard now(one) == x else { throw Trouble.changedMeanwhile }
            }
        }
    }
    private func compareMarks(_ a: Int32, _ b: Int32, _ isExact: Bool) throws {
        for name in markNames(a) where !Hand.ownMarks.contains(name) && name != "com.apple.FinderInfo" {
            guard let one = mark(a, name), one == mark(b, name) else { throw isExact ? Trouble.changedSince : .losesMarks }
        }
        guard isExact else { return }
        for name in markNames(b) where !Hand.ownMarks.contains(name) && mark(a, name) != mark(b, name) { throw Trouble.changedSince }
    }
    /// Those that macOS gives each file by itself.
    static let ownMarks: Set = ["com.apple.provenance", "com.apple.quarantine", "com.apple.macl", "com.apple.rootless", "com.apple.lastuseddate#PS"]
    private func markNames(_ file: Int32) -> [String] {
        let size = flistxattr(file, nil, 0, 0)
        guard size > 0 else { return [] }
        var names = [CChar](repeating: 0, count: size)
        let got = flistxattr(file, &names, size, 0)
        return names.prefix(max(0, got)).split(separator: 0).map { String(decoding: $0.map(UInt8.init(bitPattern:)), as: UTF8.self) }
    }
    private func mark(_ file: Int32, _ name: String) -> [UInt8]? {
        let size = fgetxattr(file, name, nil, 0, 0, 0)
        guard size >= 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        return size == 0 || fgetxattr(file, name, &bytes, size, 0, 0) == size ? bytes : nil
    }
    /// The tags and other marks of an open file, with what they say.
    func marks(_ file: Int32) -> [(name: String, value: [UInt8])] { markNames(file).compactMap { name in mark(file, name).map { (name, $0) } } }
    private func fill(_ file: Int32, _ buffer: UnsafeMutableRawPointer, _ wanted: Int, _ place: off_t) throws {
        var got = 0
        while got < wanted {
            let n = pread(file, buffer + got, wanted - got, place + off_t(got))
            if n < 0 { if errno == EINTR { continue }; throw Trouble(errno) }
            if n == 0 { throw Trouble.differs }
            got += n
        }
    }

    /// After a power cut: is something in the copy shorter or emptier than in the original, although it has the same date, or not there at all?
    /// `at`: when it was copied, in nanoseconds; what the original got later is not missed.
    /// `isMore`: somebody has worked in it since, so that it must not be thrown away.
    func isCutShort(_ copy: Folder, _ name: String, _ original: Folder, _ other: String, at: Int64, _ course: Course = Course()) throws -> (isCut: Bool, isMore: Bool) {
        guard let x = try copy.facts(name), let y = try original.facts(other), x.kind == y.kind else { return (false, true) }
        switch x.kind {
        case .link, .special: return (false, false)
        case .file:
            // FAT rounds to two seconds, exFAT to hundredths of one.
            // Two dates far apart differ by more than Int64 holds.
            let apart = UInt64(bitPattern: max(x.modified, y.modified) &- min(x.modified, y.modified))
            guard apart <= (x.modified % 10_000_000 == 0 ? 2_000_000_000 : 0) else { return (false, true) }
            guard x.size == y.size else { return (true, false) }
            do { try compare(copy, name, original, other, course); return (false, false) } catch Trouble.differs { return (true, false) } catch Trouble.losesMarks { return (false, false) }
        case .folder:
            let a = try Folder(name, in: copy), b = try Folder(other, in: original)
            // A folder is newer when something was put into it or taken out of it. FAT rounds up to two seconds.
            func isLater(_ f: Facts) -> Bool { f.modified > at + 2_000_000_000 }
            var all = (isCut: false, isMore: isLater(x))
            for child in try a.items() where child != ".DS_Store" { let one = try isCutShort(a, child, b, child, at: at, course); all = (all.isCut || one.isCut, all.isMore || one.isMore) }
            // What is missing says nothing when either of the two was changed by somebody.
            if !isLater(x), !isLater(y) { for child in try b.items() where child != ".DS_Store" {
                guard try a.facts(child) == nil, let missed = try b.facts(child), missed.created.nanoseconds <= at else { continue }
                all.isCut = true
            } }
            return all
        }
    }

    // MARK: Looking through

    /// Calls for the item and for everything in it, with the path below the item.
    func walk(_ folder: Folder, _ name: String, _ path: String = "", _ visit: (String, Facts) throws -> Void) throws {
        try naming(name) {
            guard let facts = try folder.facts(name) else { throw Trouble.notThere }
            try visit(path, facts)
            guard facts.kind == .folder, facts.device == folder.facts?.device else { return }
            let inside = try Folder(name, in: folder)
            for child in try inside.items().sorted() { try walk(inside, child, path + "/" + child, visit) }
        }
    }

    /// A number that changes when anything in the item does: names, sizes and dates of all files. Finder's own notes don't count.
    /// `look` is shown everything on the way.
    func fingerprint(_ folder: Folder, _ name: String, _ look: (String, Facts) -> Void = { _, _ in }) throws -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func add(_ byte: UInt8) { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        try walk(folder, name) { path, facts in
            look(path, facts)
            guard !path.hasSuffix("/.DS_Store") else { return }
            path.utf8.forEach(add)
            add(0)
            facts.kind.rawValue.utf8.forEach(add)
            // Making and removing things in a folder changes its own date; what is in it is looked at anyway.
            if facts.kind != .folder { for n in [UInt64(bitPattern: facts.size), UInt64(bitPattern: facts.modified)] { for i in 0..<8 { add(UInt8(truncatingIfNeeded: n >> (UInt64(i) * 8))) } } }
        }
        return hash
    }
}
