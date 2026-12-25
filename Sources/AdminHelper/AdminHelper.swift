import Darwin

// Moves and deletes single items with the rights of the administrator, for the one change that the user has just agreed to in the window
// of macOS. It is no part of the running program: `Administrator` starts it through macOS, gives it the number of the user and the
// agreed items as arguments ("disk:number" of each), and tells it through the pipe what to do. It ends with the pipe. It checks everything by itself, whatever was
// checked before, never follows a link, and knows nothing but the calls of macOS for files.

struct Refused: Error { let number: Int32; init(_ number: Int32) { self.number = number } }
/// The item or the folder is not the one that was agreed to.
let isOther = Refused(ESTALE)
/// It is one that nobody may take away. A number that macOS itself never gives for a file.
let isSealed = Refused(EAUTH)

let seals = UInt32(SF_RESTRICTED | SF_NOUNLINK | SF_IMMUTABLE | SF_APPEND), locks = UInt32(UF_IMMUTABLE | UF_APPEND)
let agreed = Set(CommandLine.arguments.dropFirst(2))
/// Of the user who asked, whose number comes first.
let home = CommandLine.arguments.dropFirst().first.flatMap { UInt32($0) }.flatMap { getpwuid($0) }.map { String(cString: $0.pointee.pw_dir) } ?? ""

func id(_ s: stat) -> String { "\(s.st_dev):\(s.st_ino)" }
func succeed(_ result: Int32) throws { if result != 0 { throw Refused(errno) } }
func look(_ folder: Int32, _ name: String) throws -> stat {
    var s = stat()
    try succeed(fstatat(folder, name, &s, AT_SYMLINK_NOFOLLOW))
    return s
}

/// Whether something may be taken away from there, or put there.
func mayTouch(_ path: String) -> Bool {
    let parts = path.split(separator: "/").map(String.init)
    guard parts.count > 1, !["System", "bin", "sbin", "dev", "cores", "Network"].contains(parts[0]) else { return false }
    switch parts[0] {
    case "usr": return parts[1] == "local"
    case "private": return parts[1] == "tmp" && parts.count > 2
    case "Volumes": return parts.count > 2
    // No other user's home, nor this one's as a whole.
    case "Users": return !home.isEmpty && parts.count > 2 && path != home + "/Library" && (path.hasPrefix(home + "/") || parts[1] == "Shared")
    default: return true
    }
}

/// macOS itself refuses a link anywhere in the path.
func open(folder path: String, _ wanted: String) throws -> Int32 {
    guard path.hasPrefix("/") else { throw isOther }
    let folder = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
    guard folder >= 0 else { throw Refused(errno) }
    var s = stat()
    guard fstat(folder, &s) == 0, id(s) == wanted else { close(folder); throw isOther }
    return folder
}
/// Where it really is, and with a name that is only a name.
func check(_ folder: Int32, _ name: String) throws {
    var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) + 1)
    guard !name.isEmpty, name != ".", name != "..", !name.utf8.contains(47), fcntl(folder, F_GETPATH, &path) == 0 else { throw isOther }
    guard mayTouch(String(cString: path) + "/" + name) else { throw isSealed }
}

func setLocks(_ folder: Int32, _ name: String, _ flags: UInt32, of s: stat) throws {
    let item = openat(folder, name, O_RDONLY | O_SYMLINK | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
    guard item >= 0 else { throw Refused(errno) }
    defer { close(item) }
    var now = stat()
    guard fstat(item, &now) == 0, id(now) == id(s) else { throw isOther }
    try succeed(fchflags(item, flags))
}

func move(_ from: Int32, _ name: String, _ item: String, _ to: Int32, _ new: String) throws {
    try check(from, name)
    try check(to, new)
    let s = try look(from, name)
    guard id(s) == item, agreed.contains(item) else { throw isOther }
    guard s.st_flags & seals == 0 else { throw isSealed }
    // A locked one can't be moved. It is locked again at its goal.
    let isLocked = s.st_flags & locks != 0
    if isLocked { try setLocks(from, name, s.st_flags & ~locks, of: s) }
    guard renameatx_np(from, name, to, new, UInt32(RENAME_EXCL)) == 0 else {
        let number = errno
        if isLocked { try? setLocks(from, name, s.st_flags, of: s) }
        throw Refused(number)
    }
    // Between the look and the move somebody may have put something else there.
    guard let there = try? look(to, new), id(there) == item else {
        _ = renameatx_np(to, new, from, name, UInt32(RENAME_EXCL))
        throw isOther
    }
    if isLocked { try? setLocks(to, new, s.st_flags, of: s) }
}

func names(in folder: Int32) throws -> [String] {
    let copy = openat(folder, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard copy >= 0, let stream = fdopendir(copy) else { let number = errno; if copy >= 0 { close(copy) }; throw Refused(number) }
    defer { closedir(stream) }
    var all: [String] = []
    errno = 0
    while let entry = readdir(stream) {
        let name = withUnsafePointer(to: &entry.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) } }
        if name != ".", name != ".." { all.append(name) }
        errno = 0
    }
    if errno != 0 { throw Refused(errno) }
    return all
}
/// Opens a folder in a folder, and it is the one that was looked at.
func enter(_ folder: Int32, _ name: String, _ s: stat) throws -> Int32 {
    let inside = openat(folder, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard inside >= 0 else { throw Refused(errno) }
    var now = stat()
    guard fstat(inside, &now) == 0, id(now) == id(s) else { close(inside); throw isOther }
    return inside
}
/// Nothing in it is sealed or on another disk. Looked at before anything goes.
func checkAll(_ folder: Int32, _ name: String, _ disk: dev_t) throws {
    let s = try look(folder, name)
    if s.st_dev != disk { throw Refused(EBUSY) }
    if s.st_flags & seals != 0 { throw isSealed }
    guard s.st_mode & S_IFMT == S_IFDIR else { return }
    let inside = try enter(folder, name, s)
    defer { close(inside) }
    for child in try names(in: inside) { try checkAll(inside, child, disk) }
}
nonisolated(unsafe) var removed: Int32 = 0
func remove(_ folder: Int32, _ name: String, _ disk: dev_t) throws {
    let s = try look(folder, name)
    if s.st_dev != disk { throw Refused(EBUSY) }
    let isLocked = s.st_flags & locks != 0
    if isLocked { try setLocks(folder, name, s.st_flags & ~locks, of: s) }
    var isGone = false
    defer { if isLocked, !isGone { try? setLocks(folder, name, s.st_flags, of: s) } }
    if s.st_mode & S_IFMT == S_IFDIR {
        let inside = try enter(folder, name, s)
        defer { close(inside) }
        for child in try names(in: inside) { try remove(inside, child, disk) }
        try succeed(unlinkat(folder, name, AT_REMOVEDIR))
    } else { try succeed(unlinkat(folder, name, 0)) }
    isGone = true
    removed += 1
}

func read(_ count: Int) -> [UInt8]? {
    var all = [UInt8](repeating: 0, count: count), got = 0
    while got < count {
        let n = all.withUnsafeMutableBytes { Darwin.read(0, $0.baseAddress! + got, count - got) }
        if n < 0, errno == EINTR { continue }
        guard n > 0 else { return nil }
        got += n
    }
    return all
}
func answer(_ number: Int32) {
    let all = [number, removed]
    _ = all.withUnsafeBytes { write(1, $0.baseAddress!, $0.count) }
}

/// An order is a list of words, each ended by a zero: "move", folder, its id, name, id of the item, folder, its id, new name; or "remove" and the first four.
func carryOut(_ words: [String]) throws {
    guard words.count == 8 && words[0] == "move" || words.count == 5 && words[0] == "remove" else { throw Refused(EINVAL) }
    let folder = try open(folder: words[1], words[2])
    defer { close(folder) }
    if words[0] == "move" {
        let goal = try open(folder: words[5], words[6])
        defer { close(goal) }
        return try move(folder, words[3], words[4], goal, words[7])
    }
    try check(folder, words[3])
    let s = try look(folder, words[3])
    var above = stat()
    guard id(s) == words[4], agreed.contains(words[4]), fstat(folder, &above) == 0 else { throw isOther }
    try checkAll(folder, words[3], above.st_dev)
    try remove(folder, words[3], above.st_dev)
}

@main enum AdminHelper {
    static func main() {
        signal(SIGPIPE, SIG_IGN)
        umask(0o077)
        // All of its rights, not only half of them, so that no program of the user can reach it.
        if geteuid() == 0, setgid(0) != 0 || setuid(0) != 0 { exit(1) }
        // Folders can lie deep in each other, and each is open while its contents are deleted.
        var most = rlimit(rlim_cur: 10240, rlim_max: 10240)
        setrlimit(RLIMIT_NOFILE, &most)
        _ = write(1, "ready\n", 6)
        while true {
            // Nobody waits here for ever. No alarm: a program that is started from a queue gets none.
            var order = pollfd(fd: 0, events: Int16(POLLIN), revents: 0)
            guard poll(&order, 1, 600_000) > 0 else { break }
            guard let head = read(4), case let count = head.reduce(0, { $0 << 8 | Int($1) }), count > 0, count < 1 << 16, let body = read(count), body.last == 0 else { break }
            removed = 0
            do {
                try carryOut(body.dropLast().split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) })
                answer(0)
            } catch { answer((error as? Refused)?.number ?? EIO) }
        }
    }
}
