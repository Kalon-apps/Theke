import Darwin
import Foundation

/// Enough to know an item again after a restart.
struct Mark: Codable, Equatable {
    let kind: Facts.Kind
    let number: UInt64
    let seconds: Int
    let nanoseconds: Int
    /// Not in the notes of older versions.
    var wasEmpty: Bool?
    init(_ f: Facts) { (kind, number, seconds, nanoseconds, wasEmpty) = (f.kind, f.number, f.created.tv_sec, f.created.tv_nsec, f.kind == .file && f.size == 0) }
    static func == (a: Mark, b: Mark) -> Bool { a.kind == b.kind && a.number == b.number && a.seconds == b.seconds && a.nanoseconds == b.nanoseconds }
    /// Some disks (exFAT) give an empty file another number each time.
    func fits(_ f: Facts?) -> Bool {
        guard let f else { return false }
        let now = Mark(f)
        return now == self || wasEmpty != false && f.kind == .file && f.size == 0 && now.kind == kind && now.seconds == seconds && now.nanoseconds == nanoseconds
    }
}

/// One of many renamings that are done as a whole.
struct Moved: Codable, Equatable { let from: String, to: String; let mark: Mark }
/// A folder that is found again although it was renamed, or although its disk was away.
struct Place: Codable, Equatable { let path: String, number: UInt64, disk: String }

/// What was done with one item, told so that it can be turned around.
enum Step: Codable, Equatable {
    /// Something new stands here. `print` tells whether it was changed since; `twin` is what it was copied from.
    case made(String, print: UInt64, twin: String?)
    case moved(String, String, Mark)
    /// `to` is nil if the place in the Trash isn't known.
    case trashed(String, to: String?, Mark)
    /// Gone for good. After a move to another disk `twin` is the copy there, which was compared.
    /// `marks`: how it and what is in it was held, by the path in it, for the way back.
    case removed(String, twin: String?, marks: [String: Marks]? = nil)
    /// What stands here has lost a part of what was in it, for good.
    case partGone(String)
    /// Many names changed as one: all of them, or none.
    case renamed([Moved])
    /// Only its marks were changed.
    case marked(String, Mark, was: Marks, now: Marks)

    /// Where the item is after it.
    var now: String? {
        switch self { case .made(let p, _, _), .moved(_, let p, _), .marked(let p, _, _, _): return p
        case .trashed, .removed, .partGone, .renamed: return nil }
    }
    var place: String {
        switch self { case .made(let p, _, _), .moved(let p, _, _), .trashed(let p, _, _), .removed(let p, _, _), .partGone(let p), .marked(let p, _, _, _): return p
        case .renamed(let all): return all.first?.from ?? "" }
    }
}

/// One item on its way. It is written down before the first change.
struct Plan: Codable, Equatable {
    /// `make`: something new, as a folder, a link, an archive or what was in one. It is made in the hidden folder at `work`.
    enum Kind: String, Codable { case copy, move, cross, trash, remove, make, mark }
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
    /// The numbers of the folders they are in, which can be renamed on the way.
    var sourceFolder: UInt64 = 0, targetFolder: UInt64 = 0
    /// Only where the marks are changed.
    var was: Marks?, now: Marks?
    /// Something keeps it where it is, and the user has said that it may be taken off.
    var loosening: Loosening?
    /// Before it goes to another disk: see `Step.removed`.
    var marks: [String: Marks]?
}

enum Line: Codable {
    case change(ChangeNote)
    /// Its path, with the number of the folder it is in.
    case workFolder(String, disk: String, number: UInt64)
    case begin(Plan)
    /// These copies to another disk are made next, from then on. One wait on the disk is enough for all of them: should the power take the notes of a
    /// single one, the next start still knows what to look for.
    case coming([Plan], at: Int64)
    /// The name that something new gets, known only when it is whole.
    case naming(String)
    /// It is whole and gets its place now.
    case placing(Mark, print: UInt64)
    /// Its bytes were written, and not shared with the original. After a power cut some of them may be missing.
    case written(at: Int64)
    /// An empty item is made that holds this name for the other.
    case holding(String, from: String)
    /// The copy was compared; the original is being removed.
    case removing
    case done([Step])
    /// The user has said yes to taking off what holds something, in the middle of the change.
    case loosening
    /// This is open until the change is over.
    case opened(Opened)
    /// These renamings are about to be made, in this order. `done` follows when all of them are.
    case renaming([Moved], in: [Place])
    /// Undo and redo: the item with this number is being turned around, by all steps up to `turned`; or it was turned back.
    case turning(Int)
    case turned
    case back
    /// What was made here was not whole and is gone again.
    case void(String)
    /// The same, but what it had replaced is still in the Trash.
    case voidOnly(String)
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
    /// The user has said yes to taking off what holds an item. That holds for undo and redo, too.
    var isLoosening: Bool?
}

/// The notes of all changes: one file for each, a line for each step, on the disk before the step is taken.
final class Journal {
    let folder: String
    private var file: Int32 = -1
    /// The one that is being written.
    private(set) var number = 0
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

    var numbers: [Int] { ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).compactMap { $0.hasSuffix(".jsonl") ? Int($0.dropLast(6)) : nil }.sorted() }

    /// The two lists follow from the first lines of the notes.
    func load() {
        (undo, redo) = ([], [])
        notes = numbers.compactMap { n in note(n).map { (n, $0) } }
        for (number, note) in notes { file(number, note) }
    }
    private var notes: [(number: Int, note: ChangeNote)] = []
    /// Notes that are over don't change any more, so they are read only once.
    private var known: [Int: (items: [[Step]], turned: Set<Int>)] = [:]
    private func content(_ number: Int) -> (items: [[Step]], turned: Set<Int>) {
        if let known = known[number] { return known }
        let lines = lines(number), content = (Journal.items(lines), Journal.turned(lines))
        if case .end? = lines.last { known[number] = content }
        return content
    }
    /// The items of a change that were not turned around yet, with their numbers in it.
    func left(_ number: Int) -> [(number: Int, steps: [Step])] {
        let gone = notes.filter { $0.note.of == number }.reduce(into: Set<Int>()) { $0.formUnion(content($1.number).turned) }
        return content(number).items.enumerated().filter { !gone.contains($0.offset) }.map { ($0.offset, $0.element) }
    }
    private func file(_ number: Int, _ note: ChangeNote) {
        switch note.role {
        case .change: undo.append(number); redo = []
        case .undo: undo.removeAll { $0 == note.of && left($0).isEmpty }; redo.append(number)
        case .redo: redo.removeAll { $0 == note.of && left($0).isEmpty }; undo.append(number)
        }
    }

    // MARK: Writing

    private var reserve: String { folder + "/reserve" }
    /// One megabyte that is kept for the notes, so that things can be thrown away also when the disk is full.
    private func keepReserve(orUse isNeeded: Bool) {
        var s = statfs()
        guard statfs(folder, &s) == 0 else { return }
        let size = 1 << 20, free = Int64(s.f_bavail) * Int64(s.f_bsize)
        if isNeeded, free < size { unlink(reserve) }
        guard free > size * 16, access(reserve, F_OK) != 0 else { return }
        let file = open(reserve, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard file >= 0 else { return }
        // Something that can't be stored as an empty space.
        if (0..<(size / 4096)).contains(where: { _ in write(file, [UInt8](repeating: 0x5a, count: 4096), 4096) != 4096 }) { unlink(reserve) }
        close(file)
    }

    func begin(_ note: ChangeNote, makesRoom: Bool = false) throws -> Int {
        keepReserve(orUse: makesRoom)
        let number = (numbers.last ?? 0) + 1
        file = open(path(number), O_WRONLY | O_CREAT | O_EXCL | O_APPEND | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw Trouble(errno) }
        do { try add(.change(note)) } catch { end(); unlink(path(number)); throw error }
        self.number = number
        load()
        return number
    }
    func goOn(_ number: Int) throws {
        file = open(path(number), O_WRONLY | O_APPEND | O_CLOEXEC)
        guard file >= 0 else { throw Trouble(errno) }
        // The last line may have been cut off by the crash.
        _ = write(file, "\n", 1)
    }
    /// On the disk before anything that is done after it.
    func add(_ line: Line) throws {
        beforeNote?()
        var data = try JSONEncoder().encode(line)
        data.append(10)
        let written = data.withUnsafeBytes { write(file, $0.baseAddress!, $0.count) }
        guard written == data.count else {
            let number = errno
            // Half a line would spoil the next one.
            if written > 0 { ftruncate(file, lseek(file, 0, SEEK_END) - off_t(written)) }
            throw written < 0 ? Trouble(number) : Trouble.full
        }
        isAhead = true
        switch line {
        // Nothing of the item follows these. The next note takes them along to the disk before anything else is done, and should the power fail
        // in between, the item is found as after a crash just before them. That halves the waiting for many small items.
        case .done, .turned, .written: return
        case .workFolder(_, let there, _) where there != disk: try wait(F_FULLFSYNC)
        case .opened(let one) where one.disk != disk: try wait(F_FULLFSYNC)
        // Another disk could lose this note and still keep that the lock is off.
        case .begin(let plan) where plan.loosening != nil && plan.sourceDisk != disk: try wait(F_FULLFSYNC)
        case .coming, .placing where isElsewhere, .removing where isElsewhere: try wait(F_FULLFSYNC)
        default: try wait()
        }
    }
    /// Something in the file is not on the disk yet.
    private var isAhead = false
    /// What is done after a note is not on its disk before the note is. For another disk that says nothing, so there the note itself must have arrived.
    var isElsewhere = false
    private(set) lazy var disk = (try? Folder(folder))?.volume
    func wait(_ how: Int32 = F_BARRIERFSYNC) throws {
        guard isAhead, file >= 0 else { return }
        if fcntl(file, how) != 0, fsync(file) != 0 { throw Trouble(errno) }
        isAhead = false
        onWait?(how == F_FULLFSYNC)
    }
    /// For tests: whether the notes have now arrived for sure, or are only in order.
    var onWait: ((_ isSure: Bool) -> Void)?
    func end() { if file >= 0 { close(file); file = -1 } }
    /// Takes away the notes that can't be undone or done again any more.
    func tidy() {
        undo.removeFirst(max(0, undo.count - Journal.kept))
        let needed = Set(undo + redo)
        // One that turned only a part of another is needed as long as the other.
        for (old, note) in notes where !needed.contains(old) && !(note.of.map(needed.contains) ?? false) && isEnded(old) && !isNeededInTrash(old) { unlink(path(old)); known[old] = nil }
    }

    /// Something lies in the Trash without the lock or protection it had, and only this note knows of that: Put Back asks for it.
    private func isNeededInTrash(_ number: Int) -> Bool {
        content(number).items.joined().contains { step in
            guard case .marked(let path, let mark, let was, let now) = step, was.acl != nil, was.loose != was, now.loose == now else { return false }
            let (folder, name) = Worker.split(path)
            return mark.fits((try? Folder(folder))?.facts(orNil: name))
        }
    }

    // MARK: Reading

    func lines(_ number: Int, first: Bool = false) -> [Line] {
        guard let data = FileManager.default.contents(atPath: path(number)) else { return [] }
        let parts = data.split(separator: 10, maxSplits: first ? 1 : .max)
        return (first ? parts.prefix(1) : parts[...]).compactMap { try? JSONDecoder().decode(Line.self, from: $0) }
    }
    func note(_ number: Int) -> ChangeNote? { if case .change(let note)? = lines(number, first: true).first { return note }; return nil }
    /// Whether the user has said yes to taking off what holds something.
    func isLoosening(_ number: Int) -> Bool { note(number)?.isLoosening == true || lines(number).contains { if case .loosening = $0 { return true }; return false } }
    /// Whether an item in it was begun and not brought to an end.
    func isOpen(_ number: Int) -> Bool {
        var open = false
        for line in lines(number) { switch line { case .begin: if open { return true }; open = true; case .renaming: open = true; case .done: open = false; default: break } }
        return open
    }
    /// When something was last written into it.
    func date(_ number: Int) -> Int64? {
        var s = stat()
        return stat(path(number), &s) == 0 ? Int64(s.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(s.st_mtimespec.tv_nsec) : nil
    }
    func forget(_ number: Int) { end(); unlink(path(number)); known[number] = nil; load() }
    private func isEnded(_ number: Int) -> Bool { if case .end? = lines(number).last { return true }; return false }
    var unended: [Int] { numbers.filter { !isEnded($0) } }
    /// What was done, item by item.
    func items(_ number: Int) -> [[Step]] { Journal.items(lines(number)) }
    private static func items(_ lines: [Line]) -> [[Step]] {
        var all: [[Step]] = [], group: [Step]?
        func close() { if let steps = group, !steps.isEmpty { all.append(steps) }; group = nil }
        for line in lines {
            switch line {
            case .turning: close(); group = []
            case .turned: close()
            case .back: group = nil
            case .done(let steps): if group != nil { group! += steps } else if !steps.isEmpty { all.append(steps) }
            case .void(let path): all.removeAll { $0.contains { if case .moved(_, path, _) = $0 { return true }; return $0.place == path } }
            case .voidOnly(let path):
                all = all.compactMap { steps in
                    func isMade(_ s: Step) -> Bool { if case .made(path, _, _) = s { return true }; return false }
                    if steps.contains(where: isMade) { return steps.filter { !isMade($0) } }
                    return steps.contains { $0.place == path } ? nil : steps
                }
            default: break
            }
        }
        close()
        return all
    }
    private static func turned(_ lines: [Line]) -> Set<Int> {
        var all: Set<Int> = [], open: Int?, hasSteps = false
        for line in lines {
            switch line {
            case .turning(let number): if let open, hasSteps { all.insert(open) }; (open, hasSteps) = (number, false)
            case .turned: if let open { all.insert(open) }; open = nil
            case .back: open = nil
            case .done(let steps): hasSteps = hasSteps || !steps.isEmpty
            default: break
            }
        }
        if let open, hasSteps { all.insert(open) }
        return all
    }
    /// Where in the Trash the item is that was replaced here. Nil if nothing was, and a nil in it if the place is not known.
    func replaced(_ path: String, _ number: Int) -> String?? {
        for steps in items(number) where steps.contains(where: { if case .made(path, _, _) = $0 { return true }; return false }) {
            for case .trashed(path, let to, _) in steps { return .some(to) }
        }
        return nil
    }
    /// What was done so far with the item that is being turned around; nil if none is.
    func half(_ number: Int) -> [Step]? {
        var steps: [Step]?
        for line in lines(number) {
            switch line {
            case .turning: steps = []
            case .turned, .back: steps = nil
            case .done(let more): steps? += more
            default: break
            }
        }
        return steps
    }
    /// What was copied by writing bytes, with what it was copied from.
    func written(_ number: Int) -> [(path: String, twin: String, mark: Mark, at: Int64)] {
        var all: [(path: String, twin: String, mark: Mark, at: Int64)] = [], written: Int64?, mark: Mark?, coming: [String: Int64] = [:]
        for line in lines(number) {
            switch line {
            case .coming(let plans, let at): for plan in plans { coming[plan.target] = at }
            case .begin(let plan): (written, mark) = (plan.kind == .copy ? coming[plan.target] : nil, plan.mark)
            case .written(let at): written = at
            case .done(let steps): if let written, let mark { for case .made(let path, _, let twin?) in steps { all.append((path, twin, mark, written)) } }; written = nil
            default: break
            }
        }
        return all
    }
}
