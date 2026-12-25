// Only in a build made for it, like Trial.
#if MEASURING
import Foundation
import FileWorker

/// `--measure-copy ROOT SOURCE GOAL`: how long the file worker takes for the folder SOURCE as one item, and for everything in it item by item. ROOT is a made-up folder
/// that holds both, and also the notes and a stand-in for the Trash. GOAL may be a disk that is mounted below ROOT.
enum MeasureCopy {
    private struct Bin: TrashCan {
        let folder: String
        func put(_ path: String) throws -> String {
            let target = folder + "/" + UUID().uuidString
            guard rename(path, target) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            return target
        }
    }

    static func run(_ arguments: [String]) -> Never {
        guard let i = arguments.firstIndex(of: "--measure-copy"), arguments.count > i + 3 else { print("--measure-copy ROOT SOURCE GOAL"); exit(2) }
        let root = arguments[i + 1], source = arguments[i + 2], goal = arguments[i + 3], bin = root + "/bin"
        guard root.contains("/scratchpad/"), source.hasPrefix(root + "/"), goal.hasPrefix(root + "/") else { print("only in a made-up folder"); exit(2) }
        try? FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
        let worker = Worker(journal: root + "/notes", trash: Bin(folder: bin), name: "measure") { $0.hasPrefix(root + "/") }
        worker.home = root
        func time(_ name: String, _ work: () -> Outcome?) -> Outcome? {
            let began = DispatchTime.now(), cpu = clock()
            let outcome = work(), all = Double(DispatchTime.now().uptimeNanoseconds - began.uptimeNanoseconds) / 1e9
            print(String(format: "%@: %.2f s, processor %.2f s", name, all, Double(clock() - cpu) / Double(CLOCKS_PER_SEC)) + ", \(outcome?.count ?? 0) done, \(outcome?.problems.count ?? 0) problems")
            outcome?.problems.prefix(2).forEach { print("  \($0)") }
            return outcome
        }
        let whole = goal + "/" + (source as NSString).lastPathComponent, many = goal + "/many"
        _ = time("copy as one folder") { worker.perform(.copy([source], to: goal)) }
        _ = time("undo") { worker.undo() }
        if arguments.contains("--one") { exit(0) }
        try? FileManager.default.createDirectory(atPath: many, withIntermediateDirectories: false)
        let items = ((try? FileManager.default.contentsOfDirectory(atPath: source)) ?? []).sorted().map { source + "/" + $0 }
        _ = time("copy \(items.count) selected items") { worker.perform(.copy(items, to: many)) }
        let copies = items.map { many + "/" + ($0 as NSString).lastPathComponent }, moved = goal + "/moved"
        try? FileManager.default.createDirectory(atPath: moved, withIntermediateDirectories: false)
        _ = time("move them") { worker.perform(.move(copies, to: moved)) }
        _ = time("undo the move") { worker.undo() }
        _ = time("put them in the Trash") { worker.perform(.trash(copies)) }
        _ = time("take them out again") { worker.undo() }
        _ = time("delete them permanently") { worker.perform(.deleteForGood(copies)) }
        exit(FileManager.default.fileExists(atPath: whole) ? 1 : 0)
    }
}
#endif
