import Foundation

/// Where Home and the program's own files are. Tests give another Home.
public struct Surroundings: Sendable {
    public let home: String
    /// Holds config.toml, colors.toml and pins.txt.
    public let settingsFolder: String
    /// Holds what the program remembers by itself.
    public let stateFolder: String

    public init(_ environment: [String: String] = ProcessInfo.processInfo.environment) {
        home = Paths.clean(environment["HOME"].flatMap { $0.hasPrefix("/") ? $0 : nil } ?? NSHomeDirectory())
        let config = environment["XDG_CONFIG_HOME"].flatMap { $0.hasPrefix("/") ? Paths.clean($0) : nil } ?? home + "/.config"
        settingsFolder = config + "/" + Product.command
        stateFolder = home + "/Library/Application Support/" + Product.name
    }

    public var configFile: String { settingsFolder + "/config.toml" }
    public var colorsFile: String { settingsFolder + "/colors.toml" }
    public var palettesFolder: String { settingsFolder + "/palettes" }
    public var pinsFile: String { settingsFolder + "/pins.txt" }
    public var commandsFile: String { settingsFolder + "/commands.toml" }
}

/// "/" is looked for as a byte: with an accent after it, Swift takes both for one letter, but macOS doesn't.
public enum Paths {
    private static func parts(_ path: some StringProtocol) -> [String] { path.utf8.split(separator: 47).map { String(decoding: $0, as: UTF8.self) } }
    /// Takes out "//", "/./" and "/../" and the "/" at the end. Links are left as they are.
    public static func clean(_ path: String) -> String {
        var parts: [String] = []
        for part in Paths.parts(path) where part != "." {
            if part == ".." { _ = parts.popLast() } else { parts.append(part) }
        }
        return "/" + parts.joined(separator: "/")
    }

    public static func parent(_ path: String) -> String? {
        guard path != "/", let slash = path.utf8.lastIndex(of: 47) else { return nil }
        return slash == path.startIndex ? "/" : String(path[..<slash])
    }

    public static func name(_ path: String) -> String { path == "/" ? "/" : String(path[(path.utf8.lastIndex(of: 47).map(path.utf8.index(after:)) ?? path.startIndex)...]) }

    public static func join(_ folder: String, _ name: String) -> String { folder == "/" ? "/" + name : folder + "/" + name }

    public static func isInside(_ path: String, _ folder: String) -> Bool { folder == "/" || path == folder || path.hasPrefix(folder + "/") || path.utf8.starts(with: (folder + "/").utf8) }

    /// "~/Projects", "../x" and "x" as whole paths.
    public static func expand(_ typed: String, from folder: String, home: String) -> String {
        if typed == "~" { return home }
        if typed.hasPrefix("~/") { return clean(home + "/" + typed.dropFirst(2)) }
        return clean(typed.hasPrefix("/") ? typed : folder + "/" + typed)
    }

    /// Home becomes "~".
    public static func short(_ path: String, home: String) -> String {
        guard home != "/", isInside(path, home) else { return path }
        return "~" + path.dropFirst(home.count)
    }

    public struct Crumb: Equatable, Sendable { public let title: String, path: String }

    /// The steps from Home, or from the disk, to a folder. `isShort` leaves out the way to iCloud Drive.
    public static func crumbs(_ path: String, home: String, inFull: Bool = false, isShort: Bool = false) -> [Crumb] {
        let start: Crumb = !inFull && isInside(path, home) ? Crumb(title: "Home", path: home) : Crumb(title: "/", path: "/")
        var all = [start]
        for part in parts(path).dropFirst(start.path == "/" ? 0 : parts(start.path).count) {
            all.append(Crumb(title: part == ".Trash" && all.last!.path == home ? "Trash" : part, path: join(all.last!.path, part)))
        }
        let cloud = join(home, Places.iCloud.folder)
        if isShort, !inFull, let i = all.firstIndex(where: { $0.path == cloud }) { all.replaceSubrange(1...i, with: [Crumb(title: Places.iCloud.title, path: cloud)]) }
        return all
    }

    /// What a typed path could become: folders first, at most `limit`. Reads one folder, so call it away from the main thread.
    public static func completions(of typed: String, from folder: String, home: String, limit: Int = 8) -> [String] {
        let cut = typed.lastIndex(of: "/").map(typed.index(after:)) ?? typed.startIndex
        let beginning = String(typed[..<cut]), begun = String(typed[cut...])
        if typed == "~" { return ["~/"] }
        let place = beginning.isEmpty ? folder : expand(beginning, from: folder, home: home)
        guard let listing = try? FolderReader.read(place) else { return [] }
        let wanted = Folding.fold(begun)
        var folders: [String] = [], files: [String] = []
        for i in Sort.byName(listing).map(Int.init) {
            let entry = listing.entries[i], name = listing.name(i)
            if entry.flags.contains(.hidden), !begun.hasPrefix(".") { continue }
            guard Folding.fold(name).hasPrefix(wanted) else { continue }
            if entry.opensAsFolder { folders.append(beginning + name + "/") } else { files.append(beginning + name) }
        }
        return Array((folders + files).prefix(limit))
    }
}
