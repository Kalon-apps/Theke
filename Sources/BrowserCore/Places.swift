import DiskArbitration
import Foundation

/// A row of the sidebar.
public struct Place: Equatable, Sendable {
    public let title: String
    public let path: String
    /// Name of one of Apple's symbols.
    public let symbol: String
    public init(title: String, path: String, symbol: String) { (self.title, self.path, self.symbol) = (title, path, symbol) }
}

public enum Places {
    /// macOS asks the user before a program may look into some places. This is the one such place that holds the path.
    /// We only look into it after the user has gone there.
    public static func askedFor(_ path: String, home: String) -> String? {
        for name in ["Desktop", "Documents", "Downloads"] where Paths.isInside(path, home + "/" + name) { return home + "/" + name }
        // Each folder in these is a place of its own: a disk, a cloud, the files of another program.
        for parent in ["/Volumes", home + "/Library/CloudStorage", home + "/Library/Containers", home + "/Library/Group Containers", home + "/Library/Mobile Documents"]
        where path != parent && Paths.isInside(path, parent) {
            return Paths.join(parent, String(path.dropFirst(parent.count + 1).prefix { $0 != "/" }))
        }
        return nil
    }

    private static let known: [String: (title: String, folder: String, symbol: String)] = [
        "home": ("Home", "", "house"), "desktop": ("Desktop", "Desktop", "menubar.dock.rectangle"), "documents": ("Documents", "Documents", "doc"),
        "downloads": ("Downloads", "Downloads", "arrow.down.circle"), "pictures": ("Pictures", "Pictures", "photo"), "music": ("Music", "Music", "music.note"),
        "movies": ("Movies", "Movies", "film"), "applications": ("Applications", "/Applications", "square.grid.2x2"), "trash": ("Trash", ".Trash", "trash"),
        "icloud": (iCloud.title, iCloud.folder, "icloud"),
    ]
    /// macOS keeps it deep in the Library, under a name nobody would look for.
    static let iCloud = (title: "iCloud Drive", folder: "Library/Mobile Documents/com~apple~CloudDocs")
    public static func title(_ path: String, home: String) -> String {
        path == home ? "Home" : path == home + "/.Trash" ? "Trash" : path == home + "/" + iCloud.folder ? iCloud.title : Paths.name(path)
    }

    /// Reads the setting. Whether the folders are there is not asked, because macOS would ask the user about some of them.
    public static func from(_ names: [String], home: String) -> [Place] {
        names.map { name in
            guard let place = known[name.lowercased()] else {
                let path = Paths.expand(name, from: home, home: home)
                return Place(title: Paths.name(path), path: path, symbol: "folder")
            }
            let path = place.folder.hasPrefix("/") ? place.folder : Paths.clean(home + "/" + place.folder)
            return Place(title: place.title, path: path, symbol: place.symbol)
        }
    }
}

/// Pinned folders: one path in each line of pins.txt, and a name after " | " if it should have another one.
/// A path that would be misunderstood, with " | " in it or a space at its end, stands in quotes.
/// Lines with "#" and empty lines stay as they are.
public struct Pins: Equatable, Sendable {
    public private(set) var lines: [String]
    public init(_ text: String = "") { lines = text.isEmpty ? [] : text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init) }

    public var text: String {
        let text = lines.joined(separator: "\n")
        return text.isEmpty || text.hasSuffix("\n") ? text : text + "\n"
    }

    private static func parse(_ line: String, home: String) -> Place? {
        let line = line.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
        if line.hasPrefix("\""), let (path, rest) = quoted(line) {
            let path = Paths.expand(path, from: home, home: home), name = rest.hasPrefix(" | ") ? rest.dropFirst(3).trimmingCharacters(in: .whitespaces) : Paths.name(path)
            return Place(title: name, path: path, symbol: "folder")
        }
        let cut = line.range(of: " | ")
        let path = Paths.expand(cut.map { line[..<$0.lowerBound].trimmingCharacters(in: .whitespaces) } ?? line, from: home, home: home)
        return Place(title: cut.map { line[$0.upperBound...].trimmingCharacters(in: .whitespaces) } ?? Paths.name(path), path: path, symbol: "folder")
    }

    private static func quoted(_ line: String) -> (path: String, rest: Substring)? {
        var path = "", i = line.index(after: line.startIndex)
        while i < line.endIndex {
            let c = line[i]
            i = line.index(after: i)
            if c == "\"" { return (path, line[i...]) }
            guard c == "\\", i < line.endIndex else { path.append(c); continue }
            path.append(line[i] == "n" ? "\n" : line[i])
            i = line.index(after: i)
        }
        return nil
    }
    private static func line(for path: String) -> String {
        let isPlain = path == path.trimmingCharacters(in: .whitespacesAndNewlines) && !path.contains(" | ") && !path.contains(where: \.isNewline) && !path.hasPrefix("#") && !path.hasPrefix("\"")
        if isPlain { return path }
        return "\"" + path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n") + "\""
    }

    public func places(home: String) -> [Place] { lines.compactMap { Pins.parse($0, home: home) } }

    /// Pins the folder before another pin, or behind the last. One that is pinned moves there with its line, and with it
    /// its name; all other lines stay where they are.
    public mutating func put(_ path: String, before: String?, home: String) {
        guard before != path, before != nil || places(home: home).last?.path != path else { return }
        func line(of folder: String) -> Int? { lines.firstIndex { Pins.parse($0, home: home)?.path == folder } }
        let pin = line(of: path).map { lines.remove(at: $0) } ?? Pins.line(for: Paths.short(path, home: home))
        if let at = before.flatMap(line) { return lines.insert(pin, at: at) }
        if let last = lines.lastIndex(where: { Pins.parse($0, home: home) != nil }) { return lines.insert(pin, at: last + 1) }
        while lines.last?.isEmpty == true { lines.removeLast() }
        lines.append(pin)
    }

    /// Adds the folder, or takes it out if it is there.
    public mutating func toggle(_ path: String, home: String) {
        let before = lines.count
        lines.removeAll { Pins.parse($0, home: home)?.path == path }
        guard lines.count == before else { return }
        while lines.last?.isEmpty == true { lines.removeLast() }
        lines.append(Pins.line(for: Paths.short(path, home: home)))
    }
}

public struct Disk: Equatable, Sendable {
    public let name: String
    public let path: String
    public let free: Int64
    /// 0 if nothing sensible can be said.
    public let total: Int64
    public let canEject: Bool
    /// A mounted .dmg or the like.
    public let isImage: Bool
    public var used: Double { total > 0 ? min(1, max(0, Double(total - free) / Double(total))) : 0 }

    public init(name: String, path: String, free: Int64, total: Int64, canEject: Bool, isImage: Bool = false) {
        (self.name, self.path, self.free, self.total, self.canEject, self.isImage) = (name, path, free, total, canEject, isImage)
    }

    /// Asks macOS for the disks. A network disk that doesn't answer can take long, so call it away from the main thread.
    public static func all() -> [Disk] {
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey, .volumeIsEjectableKey,
                                      .volumeIsRemovableKey, .volumeIsLocalKey, .volumeIsInternalKey, .volumeIsReadOnlyKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: .skipHiddenVolumes) ?? []
        let session = DASessionCreate(nil)
        return urls.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            let path = Paths.clean(url.path)
            guard Fence.allows(disk: path) else { return nil }
            let leaves = v.volumeIsEjectable == true || v.volumeIsRemovable == true || v.volumeIsLocal == false || v.volumeIsInternal == false
            return Disk(name: v.volumeLocalizedName ?? Paths.name(path), path: path, free: Int64(v.volumeAvailableCapacity ?? 0),
                        // What can't be written to is always full, which tells nothing.
                        total: path != "/" && v.volumeIsReadOnly == true ? 0 : Int64(v.volumeTotalCapacity ?? 0), canEject: path != "/" && leaves,
                        isImage: session.map { isImage(url, $0) } ?? false)
        }
    }

    private static func isImage(_ volume: URL, _ session: DASession) -> Bool {
        guard let disk = DADiskCreateFromVolumePath(nil, session, volume as CFURL), let facts = DADiskCopyDescription(disk) as? [String: Any] else { return false }
        return facts[kDADiskDescriptionDeviceModelKey as String] as? String == "Disk Image"
    }

    /// The disk a folder is on.
    public static func holding(_ path: String, in disks: [Disk]) -> Disk? {
        disks.filter { Paths.isInside(path, $0.path) }.max { $0.path.count < $1.path.count }
    }

    /// Free bytes where the folder is; quick, but still away from the main thread.
    public static func free(at path: String) -> Int64? {
        Fence.check(path)
        var s = statfs()
        return statfs(path, &s) == 0 ? Int64(s.f_bavail) * Int64(s.f_bsize) : nil
    }
}
