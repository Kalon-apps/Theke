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

    /// A folder that can be opened as one; a program or the like counts as a file.
    public static func isFolderToPin(_ path: String) -> Bool {
        guard what(path) == .folder else { return false }
        return (try? URL(fileURLWithPath: path, isDirectory: true).resourceValues(forKeys: [.isPackageKey]))?.isPackage != true
    }

    /// The path without links.
    public static func realPath(_ path: String) -> String? {
        Fence.check(path)
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    /// Where a link itself leads, one step. Nil if it is no link.
    public static func goal(ofLink path: String) -> String? {
        Fence.check(path)
        guard let goal = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else { return nil }
        let whole = goal.hasPrefix("/") ? goal : (Paths.parent(path) ?? "/") + "/" + goal
        guard goal.split(separator: "/").contains("..") else { return Paths.clean(whole) }
        // ".." goes up from where a linked folder really is, so the disk has to be asked.
        let last = (whole as NSString).lastPathComponent, isName = last != ".." && last != "."
        guard let folder = realPath(isName ? (whole as NSString).deletingLastPathComponent : whole) else { return Paths.clean(whole) }
        return isName ? (folder == "/" ? "" : folder) + "/" + last : folder
    }

    /// The path as it is written on the disk: most disks also take "documents" for "Documents". Links stay links.
    public static func written(_ path: String) -> String {
        Fence.check(path)
        guard var folder = Paths.parent(path) else { return path }
        var names = [name(of: path) ?? Paths.name(path)]
        while let up = Paths.parent(folder) {
            names.append(name(of: folder) ?? Paths.name(folder))
            folder = up
        }
        return "/" + names.reversed().joined(separator: "/")
    }
    private static func name(of path: String) -> String? { (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.nameKey]))?.name }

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

    /// Whether "a" and "A" are one name on the disk of this folder, as usual on a Mac.
    public static func ignoresCase(_ folder: String) -> Bool {
        Fence.check(folder)
        return pathconf(folder, _PC_CASE_SENSITIVE) != 1
    }
}

extension AskDisk {
    public enum Alias: Sendable { case none, lost, folder(String), file(String) }
    /// Whether this is an alias, and where it leads.
    public static func alias(_ path: String) -> Alias {
        Fence.check(path)
        // macOS calls a link an alias as well, but then follows it by its letters; `goal(ofLink:)` does that right.
        guard goal(ofLink: path) == nil else { return .none }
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
}
