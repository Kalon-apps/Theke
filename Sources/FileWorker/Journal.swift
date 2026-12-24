import Darwin
import Foundation

/// Enough to know an item again after a restart.
struct Mark: Codable, Equatable {
    let kind: Facts.Kind
    let number: UInt64
    let seconds: Int
    let nanoseconds: Int
    init(_ f: Facts) { (kind, number, seconds, nanoseconds) = (f.kind, f.number, f.created.tv_sec, f.created.tv_nsec) }
    func fits(_ f: Facts?) -> Bool { f.map { Mark($0) == self } ?? false }
}

/// What was done with one item, told so that it can be turned around.
enum Step: Codable, Equatable {
    /// Something new stands here. `print` tells whether it was changed since; `twin` is what it was copied from.
    case made(String, print: UInt64, twin: String?)
    case moved(String, String, Mark)
    /// `to` is nil if the place in the Trash isn't known.
    case trashed(String, to: String?, Mark)
    /// Gone for good. After a move to another disk `twin` is the copy there, which was compared.
    case removed(String, twin: String?)
}

/// One item on its way. It is written down before the first change.
struct Plan: Codable, Equatable {
    enum Kind: String, Codable { case copy, move, cross, trash, remove }
    let kind: Kind
    let source: String
    var target = ""
    /// Where it is made ready, in a hidden working folder beside the goal.
    var work: String?
    /// Where the original waits to be removed, after a move to another disk.
    var leaving: String?
    let mark: Mark
    /// What stands at the goal and goes to the Trash.
    var old: Mark?
    /// The disks of source and target.
    var sourceDisk = "", targetDisk = ""
}

enum Line: Codable {
    case change(ChangeNote)
    case workFolder(String, disk: String)
    case begin(Plan)
    /// It is whole and gets its place now.
    case placing(Mark, print: UInt64)
    /// The copy was compared; the original is being removed.
    case removing
    case done([Step])
    case end
}

/// The first line of each note.
struct ChangeNote: Codable, Equatable {
    enum Role: String, Codable { case change, undo, redo }
    let role: Role
    /// The change that is undone or done again.
    let of: Int?
    let title: String
    /// Can't be undone.
    var isFinal: Bool?
}

/// The notes of all changes: one file for each, a line for each step, on the disk before the step is taken.
final class Journal {
    let folder: String
    private var file: Int32 = -1
    private var lock: Int32 = -1
    /// Numbers of the changes that can be undone and done again, the last one at the end.
    private(set) var undo: [Int] = []
    private(set) var redo: [Int] = []
    static let kept = 100
    /// Tests end the program here, before each note.
    var beforeNote: (() -> Void)?

    init(folder: String) { self.folder = folder }
    deinit { end(); unlock() }

    private func path(_ number: Int) -> String { folder + "/\(number).jsonl" }

    var exists: Bool { access(folder, F_OK) == 0 }

    /// Only one program changes files at a time.
    func takeLock() throws {
        guard lock < 0 else { return }
        do { try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) } catch { throw Trouble.noPermission }
        lock = open(folder + "/lock", O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw Trouble(errno) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { close(lock); lock = -1; throw Trouble.busy }
        load()
    }
    /// Let go before closing: a program that is being started at this moment has the lock too, for an instant.
    func unlock() {
        guard lock >= 0 else { return }
        flock(lock, LOCK_UN)
        close(lock)
        lock = -1
    }

    private var numbers: [Int] { ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).compactMap { $0.hasSuffix(".jsonl") ? Int($0.dropLast(6)) : nil }.sorted() }

    /// The two lists follow from the first lines of the notes.
    private func load() {
        (undo, redo) = ([], [])
        for number in numbers {
            guard case .change(let note)? = lines(number, first: true).first else { continue }
            file(number, note)
        }
    }
    private func file(_ number: Int, _ note: ChangeNote) {
        switch note.role {
        case .change: if note.isFinal != true { undo.append(number) }; redo = []
        case .undo: undo.removeAll { $0 == note.of }; redo.append(number)
        case .redo: redo.removeAll { $0 == note.of }; undo.append(number)
        }
    }

    // MARK: Writing

    func begin(_ note: ChangeNote) throws -> Int {
        let number = (numbers.last ?? 0) + 1
        file = open(path(number), O_WRONLY | O_CREAT | O_EXCL | O_APPEND | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw Trouble(errno) }
        try add(.change(note))
        file(number, note)
        return number
    }
    func goOn(_ number: Int) throws {
        file = open(path(number), O_WRONLY | O_APPEND | O_CLOEXEC)
        guard file >= 0 else { throw Trouble(errno) }
        // The last line may have been cut off by the crash.
        _ = write(file, "\n", 1)
    }
    /// On the disk before anything that follows it.
    func add(_ line: Line) throws {
        beforeNote?()
        var data = try JSONEncoder().encode(line)
        data.append(10)
        let written = data.withUnsafeBytes { write(file, $0.baseAddress!, $0.count) }
        guard written == data.count else { throw written < 0 ? Trouble(errno) : Trouble.full }
        if fcntl(file, F_BARRIERFSYNC) != 0, fsync(file) != 0 { throw Trouble(errno) }
    }
    func end() { if file >= 0 { close(file); file = -1 } }
    /// Takes away the notes that can't be undone or done again any more.
    func tidy() {
        undo.removeFirst(max(0, undo.count - Journal.kept))
        for old in numbers where !undo.contains(old) && !redo.contains(old) && isEnded(old) { unlink(path(old)) }
    }

    // MARK: Reading

    func lines(_ number: Int, first: Bool = false) -> [Line] {
        guard let data = FileManager.default.contents(atPath: path(number)) else { return [] }
        let parts = data.split(separator: 10, maxSplits: first ? 1 : .max)
        return (first ? parts.prefix(1) : parts[...]).compactMap { try? JSONDecoder().decode(Line.self, from: $0) }
    }
    func note(_ number: Int) -> ChangeNote? { if case .change(let note)? = lines(number, first: true).first { return note }; return nil }
    /// Whether an item in it was begun and not brought to an end.
    func isOpen(_ number: Int) -> Bool {
        var open = false
        for line in lines(number) { switch line { case .begin: if open { return true }; open = true; case .done: open = false; default: break } }
        return open
    }
    func forget(_ number: Int) { end(); unlink(path(number)); load() }
    private func isEnded(_ number: Int) -> Bool { if case .end? = lines(number).last { return true }; return false }
    var unended: [Int] { numbers.filter { !isEnded($0) } }
    /// What was done, item by item.
    func items(_ number: Int) -> [[Step]] { lines(number).compactMap { if case .done(let steps) = $0, !steps.isEmpty { return steps }; return nil } }
}
