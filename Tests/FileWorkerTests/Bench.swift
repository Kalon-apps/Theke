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
