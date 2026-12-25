import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// A folder "in" with things in it, an empty folder "out", a Trash and the notes. The worker refuses every path outside.
final class Bench {
    let folder = TestFolder()
    var trash: StandInTrash { didSet { worker = Bench.worker(folder.path + "/notes", trash, folder.path); worker.home = folder.path } }
    private(set) var worker: Worker
    var path: String { folder.path }
    init() {
        trash = StandInTrash(folder.path + "/trash")
        worker = Bench.worker(folder.path + "/notes", trash, folder.path)
    }
    static func worker(_ notes: String, _ trash: TrashCan, _ root: String) -> Worker {
        Worker(journal: notes, trash: trash, name: "test") { $0.hasPrefix(root + "/") }
    }
    /// Everything in a folder: kind, content and link target of each path; hidden working folders too.
    static func tree(_ path: String) -> [String: String] {
        var all: [String: String] = [:]
        func add(_ relative: String) {
            let full = path + relative
            var s = stat()
            guard lstat(full, &s) == 0 else { all[relative] = "?"; return }
            switch s.st_mode & S_IFMT {
            case S_IFDIR:
                all[relative] = "folder"
                for name in (try? FileManager.default.contentsOfDirectory(atPath: full)) ?? [] { add(relative + "/" + name) }
            case S_IFLNK: all[relative] = "link " + ((try? FileManager.default.destinationOfSymbolicLink(atPath: full)) ?? "?")
            case S_IFREG: all[relative] = "file " + String(decoding: FileManager.default.contents(atPath: full) ?? Data(), as: UTF8.self) + " \(s.st_mtimespec.tv_sec) \(s.st_mode & 0o777)"
            default: all[relative] = "special"
            }
        }
        add("")
        return all
    }
    func tree(_ name: String) -> [String: String] { Bench.tree(path + "/" + name) }
    func p(_ name: String) -> String { path + "/" + name }
    var leftovers: [String] { Bench.tree(path).keys.filter { $0.contains("/.test-") } }
}

extension SmallDisk {
    convenience init(_ b: Bench, _ system: String, megabytes: Int = 40) { self.init(b.folder, system, megabytes: megabytes) }
}

/// Folders with a disk in them, for one test after the other, because each new disk disturbs whoever uses the Mac.
/// Emptied between two tests; one that can't be emptied is not used again.
private final class DiskPool: @unchecked Sendable {
    static let shared = DiskPool()
    private var free: [String: [(b: Bench, disk: SmallDisk)]] = [:]
    private let lock = NSLock()

    func take(_ system: String) -> (Bench, SmallDisk) {
        if let one = lock.withLock({ free[system]?.popLast() }) { return one }
        let b = Bench(), disk = SmallDisk(b, system, megabytes: 60)
        // What the system itself keeps on a disk stays.
        let names = Set(names(disk.path)).subtracting(["trash"])
        disk.whenDone = { [unowned disk] in self.giveBack(b, disk, system, names) }
        return (b, disk)
    }
    private func names(_ path: String) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] }
    private func giveBack(_ b: Bench, _ disk: SmallDisk, _ system: String, _ kept: Set<String>) {
        chmod(b.path, 0o755)
        // macOS remembers the Trash it has made on a disk, and fails when that is gone.
        let hasTrash = names(disk.path).contains(".Trashes")
        for (place, kept) in [(disk.path, kept), (b.path, Set(["disk", "disk.dmg"]))] {
            for name in names(place) where !kept.contains(name) {
                b.folder.loosenAll(String((place + "/" + name).dropFirst(b.path.count + 1)))
                try? FileManager.default.removeItem(atPath: place + "/" + name)
            }
        }
        guard !hasTrash, Set(names(disk.path)).subtracting(kept).isEmpty, Set(names(b.path)) == ["disk", "disk.dmg"] else {
            disk.whenDone = nil
            return disk.takeAway(force: true)
        }
        mkdir(disk.path + "/trash", 0o755)
        b.folder.folder("trash")
        b.trash = StandInTrash(b.p("trash"))
        lock.withLock { free[system, default: []].append((b, disk)) }
    }
    func takeAllAway() {
        for (_, disk) in lock.withLock({ free.values.joined().map { $0 } }) { disk.whenDone = nil; disk.takeAway(force: true) }
    }
}
extension Bench {
    /// For a test that needs no disk of its own. `takeAway` gives it back.
    static func withDisk(_ system: String) -> (b: Bench, disk: SmallDisk) {
        _ = atEnd
        return DiskPool.shared.take(system)
    }
    private static let atEnd: Void = { atexit { DiskPool.shared.takeAllAway() } }()
}
