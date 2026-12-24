import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// A Trash of our own: a folder in the test's folder.
final class StandInTrash: TrashCan, @unchecked Sendable {
    let main: String
    var trouble: Trouble?
    init(_ folder: String) { main = folder; try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }
    func put(_ path: String) throws -> String {
        if let trouble { throw trouble }
        // Each disk has a Trash of its own.
        var folder = main, up = (path as NSString).deletingLastPathComponent
        while up.count > 1 { if access(up + "/trash", F_OK) == 0 { folder = up + "/trash"; break }; up = (up as NSString).deletingLastPathComponent }
        for n in 0... {
            let target = folder + "/" + (n == 0 ? "" : "\(n) ") + (path as NSString).lastPathComponent
            if renamex_np(path, target, UInt32(RENAME_EXCL)) == 0 { return target }
            if errno == ENOTSUP || errno == EINVAL, access(target, F_OK) != 0, rename(path, target) == 0 { return target }
            if errno != EEXIST, access(target, F_OK) != 0 { throw Trouble(errno) }
        }
        throw Trouble.taken
    }
}

/// A folder "in" with things in it, an empty folder "out", a Trash and the notes. The worker refuses every path outside.
final class Bench {
    let folder = TestFolder()
    let trash: StandInTrash
    let worker: Worker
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
