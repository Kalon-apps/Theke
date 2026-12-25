import Darwin
import Foundation

/// The window in which macOS asks for the administrator. Only macOS sees the password. Tests have one that asks nobody.
public protocol AdministratorWindow: Sendable {
    /// The program that does the work. Nil if this build has none.
    var helper: Data? { get }
    /// Starts a program with the administrator's rights if the user agrees, else throws `Trouble.stopped`. Returns the pipe to it.
    /// `purpose` goes on after the name of this program: "move “a” to the Trash".
    func start(_ program: String, _ arguments: [String], purpose: String) throws -> Int32
}

/// Items that macOS lets only the administrator move or delete. A small program with these rights does that (Sources/AdminHelper), for one
/// change and for the items of that change only, and ends with it. Everything around it stays as for all other items: notes, undo, and what
/// happens after a crash.
final class Administrator {
    /// The helper comes out of the memory of this running program through the pipe, into a new folder that only the administrator can enter.
    /// So nobody can put another one in its place while the user reads the window. This text is fixed; names and paths never become a part of it.
    private static let script = """
        umask 077
        d=$(/usr/bin/mktemp -d /private/tmp/admin.XXXXXXXXXXXX) || exit 1
        trap '/bin/rm -rf "$d"' EXIT
        echo "$$"
        /usr/bin/head -c "$1" > "$d/helper" && /bin/chmod 500 "$d/helper" || exit 1
        shift
        "$d/helper" "$@"
        """
    private let pipe: Int32
    private let items: Set<String>
    private var child: pid_t = 0
    /// How many the last removal has removed, also if it did not come to its end.
    private(set) var removed = 0

    init(_ window: AdministratorWindow, _ items: [Facts], purpose: String) throws {
        guard let helper = window.helper else { throw Trouble.notYours }
        let ids = items.map(Administrator.id)
        self.items = Set(ids)
        // A name can hold anything, also lines that look like words of macOS.
        let line = String(purpose.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) || $0.properties.isBidiControl ? " " : Character($0) }.prefix(300))
        // No settings of anybody go along, and -p lets the shell keep its rights and take no functions.
        pipe = try window.start("/usr/bin/env", ["-i", "/bin/sh", "-p", "-c", Administrator.script, "admin", String(helper.count), String(getuid())] + ids, purpose: line)
        // If it ends early, that is no reason to end as well.
        _ = fcntl(pipe, F_SETNOSIGPIPE, 1)
        _ = fcntl(pipe, F_SETFD, FD_CLOEXEC)
        do {
            guard let number = readLine().flatMap({ pid_t($0) }) else { throw Trouble.guarded }
            child = number
            try send(helper)
            guard readLine() == "ready" else { throw Trouble.guarded }
        } catch { end(); throw error }
    }
    deinit { end() }
    private var isOver = false
    /// It ends when the pipe does.
    private func end() {
        guard !isOver else { return }
        isOver = true
        close(pipe)
        if child > 0 { while waitpid(child, nil, 0) < 0, errno == EINTR {} }
    }

    private static func id(_ facts: Facts) -> String { "\(facts.device):\(facts.number)" }
    func has(_ facts: Facts) -> Bool { items.contains(Administrator.id(facts)) }

    func move(_ from: Folder, _ name: String, _ facts: Facts, to: Folder, _ new: String) throws {
        try order(["move"] + words(from, name, facts) + [to.path, id(of: to), new])
    }
    func remove(_ name: String, in folder: Folder, _ facts: Facts) throws { try order(["remove"] + words(folder, name, facts)) }

    private func words(_ folder: Folder, _ name: String, _ facts: Facts) throws -> [String] { [folder.path, try id(of: folder), name, Administrator.id(facts)] }
    private func id(of folder: Folder) throws -> String {
        guard let facts = folder.facts else { throw Trouble.notThere }
        return Administrator.id(facts)
    }

    private func order(_ words: [String]) throws {
        removed = 0
        let body = words.reduce(into: Data()) { $0.append(contentsOf: $1.utf8); $0.append(0) }
        do { try send(Data(withUnsafeBytes(of: UInt32(body.count).bigEndian) { Array($0) }) + body) } catch { throw Trouble.rightsAreOver }
        var answer: [Int32] = [0, 0], got = 0
        while got < 8 {
            let n = answer.withUnsafeMutableBytes { read(pipe, $0.baseAddress! + got, 8 - got) }
            if n < 0, errno == EINTR { continue }
            // It is gone. What it has done by then is looked at on the disk; a deletion has perhaps begun.
            guard n > 0 else { if words[0] == "remove" { removed = 1 }; throw Trouble.guarded }
            got += n
        }
        removed = Int(answer[1])
        switch answer[0] {
        case 0: return
        case ESTALE: throw Trouble.replacedMeanwhile
        case EAUTH: throw Trouble.sealed
        case EBUSY: throw Trouble.holdsDisk
        // Even the administrator may not.
        case EPERM, EACCES: throw Trouble.guarded
        default: throw Trouble(answer[0])
        }
    }
    private func send(_ data: Data) throws {
        try data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let n = write(pipe, bytes.baseAddress! + sent, bytes.count - sent)
                if n < 0, errno == EINTR { continue }
                guard n > 0 else { throw Trouble.guarded }
                sent += n
            }
        }
    }
    private func readLine() -> String? {
        var line: [UInt8] = [], byte: UInt8 = 0
        while line.count < 32 {
            let n = read(pipe, &byte, 1)
            if n < 0, errno == EINTR { continue }
            guard n == 1 else { return nil }
            if byte == 10 { return String(decoding: line, as: UTF8.self) }
            line.append(byte)
        }
        return nil
    }
}

extension Worker {
    /// Places where the administrator's rights are asked for. Not in the home of another user, and not where macOS keeps its own.
    static func isForAdministrator(_ path: String, home: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        switch parts.first {
        case "Users": return parts.count > 2 && (path.hasPrefix(home + "/") || parts[1] == "Shared")
        case "private": return parts.count > 2 && parts[1] == "tmp"
        case "cores", "Network": return false
        default: return parts.count > 1
        }
    }

    /// Whether macOS would let only the administrator move this item. `goal`: the folder it goes to, if it leaves the one it is in.
    func needsAdministrator(_ folder: Folder, _ name: String, _ facts: Facts, leaves: Bool = true, to goal: Folder? = nil) -> Bool {
        guard administrator?.helper != nil, !facts.isSealed, hand.mayTouch(folder.path(name)), Worker.isForAdministrator(folder.path(name), home: home) else { return false }
        if let isForeign = hand.isForeign { return isForeign(facts) }
        // No password helps on a disk that can only be read.
        if access(folder.path, W_OK) != 0, errno == EROFS { return false }
        if isShut(folder) || goal.map(isShut) == true { return true }
        guard !facts.isOwn else { return false }
        if facts.isLocked { return true }
        // Of a link `access` would tell about what it leads to.
        guard facts.kind != .link else { return folder.facts.map { $0.mode & UInt16(S_ISVTX) != 0 && !$0.isOwn } == true }
        // A folder that goes to another one is written to, for its "..".
        return access(folder.path(name), _DELETE_OK) != 0 || leaves && facts.kind == .folder && access(folder.path(name), W_OK) != 0
    }

    private func isShut(_ folder: Folder) -> Bool { access(folder.path, W_OK) != 0 && folder.facts.map { !$0.isOwn } == true }

    /// Those items of a change that need it, all known before the first one is touched, so that macOS asks once.
    /// `goal`: where it goes, with its name there. Nil if it is deleted.
    typealias Foreign = [(path: String, facts: Facts, goal: String?)]
    func foreignItems(_ change: Change) throws -> Foreign {
        guard administrator?.helper != nil else { return [] }
        func some(_ paths: [String], leaves: Bool = true, to goal: String? = nil) -> Foreign {
            let goal = goal.flatMap { try? Folder($0) }
            // Nothing new goes into a folder of the administrator, whoever it belongs to. Undo and Put Back bring back what was there.
            if let goal, isShut(goal) { return [] }
            return paths.compactMap { path in
                let (parent, given) = Worker.split(path)
                guard let folder = try? Folder(parent), case let name = folder.stored(given), let facts = folder.facts(orNil: name) else { return nil }
                // To another disk it is copied, and then it would be the user's.
                if let goal, goal.facts?.device != facts.device { return nil }
                return needsAdministrator(folder, name, facts, leaves: leaves) ? (path, facts, goal?.path(name)) : nil
            }
        }
        switch change {
        case .trash(let paths): return try some(Worker.roots(paths)).map { ($0.path, $0.facts, try placeInTrash($0.path)) }
        case .move(let paths, let goal), .gather(let paths, let goal, _): return some(Worker.roots(paths), to: goal)
        case .rename(let path, let new): return some([path], leaves: false).map { ($0.path, $0.facts, Worker.join(Worker.split(path).folder, new)) }
        // Many at once are all renamed or none. After a crash that could not be brought about without the rights, so they are refused.
        case .putBack(let all): return returning(all.map { ($0.path, $0.to) })
        default: return []
        }
    }
    /// Those that go back from one path to another, perhaps into a folder of the administrator.
    private func returning(_ all: [(from: String, to: String)]) -> Foreign {
        all.compactMap { one in
            let (parent, given) = Worker.split(one.from), goal = Worker.split(one.to).folder
            guard let folder = try? Folder(parent), case let name = folder.stored(given), let facts = folder.facts(orNil: name) else { return nil }
            let there = try? Folder(goal)
            return needsAdministrator(folder, name, facts, leaves: goal != parent, to: there) ? (one.from, facts, one.to) : nil
        }
    }
    /// The same for undo and redo.
    func foreignItems(_ steps: [Step]) -> Foreign {
        guard administrator?.helper != nil else { return [] }
        return returning(steps.flatMap { step -> [(String, String)] in
            switch step {
            case .moved(let from, let to, _): return [(to, from)]
            case .trashed(let from, let to?, _): return [(to, from)]
            default: return []
            }
        })
    }
    /// The same for deleting, where also what is inside counts. `facts`: what the item is, `inside`: each thing in it.
    func isForeignInside(_ path: String, _ facts: Facts) -> Bool {
        if hand.isForeign != nil { return false }
        return !facts.isOwn && !facts.isSealed && (facts.isLocked || facts.kind == .folder && access(path, W_OK) != 0 && (try? Folder(path).names().isEmpty) != true)
    }

    /// Known before the user types a password: the Trash can be opened, as the helper needs it.
    private func placeInTrash(_ path: String) throws -> String {
        do {
            let folder = try trashCan.folder(for: path)
            _ = try Folder(folder)
            return Worker.join(folder, Worker.name(path))
        } catch Trouble.noPermission { throw Refusal(name: Worker.name(path), trouble: .trashNeedsAccess) }
    }

    /// What the user reads when things go back. It tells what will be moved, and where to, and not what the notes call the change:
    /// any program of the user can write into those.
    static func sentence(_ items: Foreign) -> String {
        func short(_ text: String, _ most: Int) -> String { text.count > most ? text.prefix(most / 2) + "…" + text.suffix(most / 2) : text }
        func list(_ all: [String], _ more: String) -> String {
            let shown = all.prefix(all.count == 3 ? 3 : 2).joined(separator: ", ")
            return all.count > 3 ? shown + " and \(all.count - 2) more \(more)" : shown
        }
        let names = list(items.map { "“\(short(Worker.name($0.path), 30))”" }, "items")
        if let one = items.first, items.count == 1, let goal = one.goal, Worker.split(goal).folder == Worker.split(one.path).folder { return "rename \(names) to “\(short(Worker.name(goal), 30))”" }
        let folders = items.compactMap { $0.goal.map { Worker.split($0).folder } }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return "move \(names) to \(list(folders.map { "“\(short($0, 60))”" }, "folders"))"
    }

    /// macOS asks the user now. Throws `.stopped` if the answer is no.
    func callAdministrator(_ items: Foreign, _ purpose: String) throws {
        guard !items.isEmpty, let administrator else { return }
        let goals = Set(items.compactMap { $0.goal.map { Worker.split($0).folder } })
        func folders() -> [String: Identity] { goals.reduce(into: [:]) { $0[$1] = (try? Folder($1))?.facts.map(Identity.init) } }
        let before = folders()
        hand.administrator = try Administrator(administrator, items.map(\.facts), purpose: purpose.prefix(1).lowercased() + purpose.dropFirst())
        // The window can stay open for long. What has another item in its place by now is not what the user was asked about, and neither is another goal.
        let after = folders()
        for one in items {
            let (parent, name) = Worker.split(one.path), goal = one.goal.map { Worker.split($0).folder }
            guard let now = (try? Folder(parent))?.facts(orNil: name), now.isSameItem(as: one.facts), goal.map({ before[$0] == after[$0] }) != false else { throw Refusal(name: name, trouble: .replacedMeanwhile) }
        }
    }

    /// It is deleted where it is. In a hidden folder what is left of it after a crash would stay for ever, since the next start has not the rights to move it.
    func deleteAsAdministrator(_ source: Folder, _ name: String, _ facts: Facts) throws {
        course.name = name
        if Worker.holdsDisk(source.path(name)) { throw Trouble.holdsDisk }
        let plan = Plan(kind: .remove, source: source.path(name), mark: Mark(facts), sourceDisk: source.volume, sourceFolder: source.number)
        try item(plan, source) { reached in
            try journal.add(.removing)
            reached.isRemoving = true
            defer { reached.removed = hand.administrator?.removed ?? 0 }
            try hand.removeAsAdministrator(name, in: source, facts)
        }
        // It is gone, also if it was stopped meanwhile. Whoever goes on looks at that.
        try? course.add(Int64(hand.administrator?.removed ?? 1))
    }
}
