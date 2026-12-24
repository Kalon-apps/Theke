import Darwin
import Foundation

/// Questions that a disk answers. A network disk whose server is gone may never do so; call these away from the main thread.
public enum AskDisk {
    public enum Answer: Sendable { case folder, file, nothing }

    /// What stands at a path, at the end of all links.
    public static func what(_ path: String) -> Answer {
        Fence.check(path)
        var s = stat()
        guard stat(path, &s) == 0 else { return .nothing }
        return s.st_mode & S_IFMT == S_IFDIR ? .folder : .file
    }

    /// The path without links.
    public static func realPath(_ path: String) -> String? {
        Fence.check(path)
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    /// Whether these items are on the disk that a folder leads to. Not known is no.
    public static func areOnOneDisk(_ paths: [String], _ folder: String) -> Bool {
        func disk(_ path: String) -> dev_t? {
            Fence.check(path)
            var s = stat()
            return stat(path, &s) == 0 ? s.st_dev : nil
        }
        guard let goal = disk(folder) else { return false }
        return Set(paths.compactMap(Paths.parent)).allSatisfy { disk($0) == goal }
    }

    /// The nearest folder above that is still there.
    public static func nearestFolder(above path: String) -> String {
        var folder = path
        while let up = Paths.parent(folder) {
            folder = up
            if what(folder) == .folder { break }
        }
        return folder
    }
}
