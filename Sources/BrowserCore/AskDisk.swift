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

    /// The nearest folder above that is still there.
    public static func nearestFolder(above path: String) -> String {
        var folder = path
        while let up = Paths.parent(folder) {
            folder = up
            if what(folder) == .folder { break }
        }
        return folder
    }

    public enum Alias: Sendable { case none, lost, folder(String), file(String) }
    /// Whether this is an alias, and where it leads.
    public static func alias(_ path: String) -> Alias {
        Fence.check(path)
        let url = URL(fileURLWithPath: path, isDirectory: false)
        guard (try? url.resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true else { return .none }
        // It may lead to a disk that isn't connected; that is no reason for macOS to ask anything.
        guard let target = try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting]) else { return .lost }
        switch what(target.path) {
        case .folder: return .folder(target.path)
        case .file: return .file(target.path)
        case .nothing: return .lost
        }
    }

    /// Whether "a" and "A" are one name on the disk of this folder, as usual on a Mac.
    public static func ignoresCase(_ folder: String) -> Bool {
        Fence.check(folder)
        return pathconf(folder, _PC_CASE_SENSITIVE) != 1
    }
}
