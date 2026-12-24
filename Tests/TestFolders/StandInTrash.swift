import Darwin
import FileWorker
import Foundation

/// A Trash of our own: a folder in the test's folder.
public final class StandInTrash: TrashCan, @unchecked Sendable {
    public let main: String
    public var trouble: Trouble?
    /// Whether it is said beforehand that there is a Trash.
    public var isThere = true
    public func isThere(for folder: String) -> Bool { isThere }
    public init(_ folder: String) { main = folder; try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }
    public func put(_ path: String) throws -> String {
        if let trouble { throw trouble }
        // Each disk has a Trash of its own.
        var folder = main, up = (path as NSString).deletingLastPathComponent
        while up.count > 1 { if access(up + "/trash", F_OK) == 0 { folder = up + "/trash"; break }; up = (up as NSString).deletingLastPathComponent }
        for n in 0... {
            let target = folder + "/" + (n == 0 ? "" : "\(n) ") + (path as NSString).lastPathComponent
            if renamex_np(path, target, UInt32(RENAME_EXCL)) == 0 { return target }
            let number = errno
            if number == ENOTSUP || number == EINVAL, access(target, F_OK) != 0, rename(path, target) == 0 { return target }
            if number != EEXIST, access(target, F_OK) != 0 { throw Trouble(number) }
        }
        throw Trouble.taken
    }
}
