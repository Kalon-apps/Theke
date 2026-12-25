#if DEBUG
import Darwin
import Foundation
import TestFolders
@testable import FileWorker

// Victim ROOT NOTES TRASH STEP KIND ANSWER GOAL PATHS…
// Does one change and ends itself without any warning before the STEP-th thing it does to the disk. Used by the tests only.
struct Trash: TrashCan {
    let folder: String
    func put(_ path: String) throws -> String {
        let own = a[1] + "/disk/trash", folder = path.hasPrefix(a[1] + "/disk/") && access(own, F_OK) == 0 ? own : self.folder
        for n in 0..<9 {
            let target = folder + "/" + (n == 0 ? "" : "\(n) ") + (path as NSString).lastPathComponent
            if renamex_np(path, target, UInt32(RENAME_EXCL)) == 0 { return target }
        }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
}
extension Trash { func folder(for path: String) throws -> String { folder } }
let a = CommandLine.arguments
guard a.count > 7, let step = Int(a[4]) else { exit(64) }
let root = a[1], paths = Array(a[8...])
nonisolated(unsafe) var count = 0
@Sendable func next() { count += 1; if count == step { kill(getpid(), SIGKILL); while true { pause() } } }
let worker = Worker(journal: a[2], trash: Trash(folder: a[3]), name: "test") { $0.hasPrefix(root + "/") }
worker.home = root
worker.hand.beforeChange = { _ in next() }
worker.journal.beforeNote = { next() }
// Items with the sticky bit stand for those of the administrator.
if a[6] == "admin" {
    worker.administrator = StandInWindow()
    worker.hand.isForeign = { $0.mode & 0o1000 != 0 }
}
let answers: [String: Conflict.Answer] = ["replace": .replace, "merge": .merge, "keepBoth": .keepBoth, "loosen": .merge]
let change: Change
switch a[5] {
case "copy": change = .copy(paths, to: a[7])
case "move": change = .move(paths, to: a[7])
case "trash": change = .trash(paths)
case "compress": change = .compress(paths, to: a[7] + "/Archive." + a[6], ArchiveKind(rawValue: a[6])!)
case "extract": change = .extract(paths, to: a[7])
case "delete": change = .deleteForGood(paths)
case "alias": change = .alias(paths, to: a[7])
case "link": change = .link(paths, to: a[7])
case "rename" where a[6] == "admin": change = .rename(paths[0], to: paths[1])
case "rename": change = .renameMany(stride(from: 0, to: paths.count, by: 2).map { Renaming(paths[$0], to: paths[$0 + 1]) })
case "putBack": change = .putBack(stride(from: 0, to: paths.count, by: 2).map { PutBack(paths[$0], to: paths[$0 + 1], makesFolder: true) })
case "empty": change = .emptyTrash(paths)
case "gather": change = .gather(paths, in: a[7], name: "new")
case "permissions": change = .attributes(paths, .permissions(allow: 0o020, deny: 0o444))
case "tags": change = .attributes(paths, .tags(add: ["Red\n6"]))
case "lock": change = .attributes(paths, .lock(true))
case "write": change = .write(Data(repeating: 0x78, count: 2_500_000), in: a[7], name: "new.txt")
case "template": change = .fromTemplate(paths[0], in: a[7], name: "new.txt")
case "newFolder": change = .newFolder(in: a[7], name: "new")
case "newFile": change = .newFile(in: a[7], name: "new")
case "undo": exit(worker.undo()?.problems.isEmpty == true ? 0 : 1)
case "redo": exit(worker.redo()?.problems.isEmpty == true ? 0 : 1)
default: exit(64)
}
let outcome = worker.perform(change, ask: { c in (c.canMerge ? answers[a[6]]! : a[6] == "keepBoth" ? .keepBoth : .replace, false) }, loosen: a[6] == "loosen" ? { _ in true } : nil)
exit(outcome.problems.isEmpty ? 0 : 1)
#endif
