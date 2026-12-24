import Darwin
import Foundation

/// Questions that a disk answers. A network disk whose server is gone may never do so; call these away from the main thread.
public enum AskDisk {
    public enum Answer: Sendable { case folder, file, nothing }

    /// What stands at a path, at the end of all links.
    public static func what(_ path: String) -> Answer {
        SlowDisk.wait(path)
        var s = stat()
        guard stat(path, &s) == 0 else { return .nothing }
        return s.st_mode & S_IFMT == S_IFDIR ? .folder : .file
    }

    /// The path without links.
    public static func realPath(_ path: String) -> String? {
        SlowDisk.wait(path)
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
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

/// Tests put a disk here that takes its time.
enum SlowDisk {
    nonisolated(unsafe) static var standIn: (@Sendable (String) -> Void)?
    static func wait(_ path: String) { standIn?(path) }
}
