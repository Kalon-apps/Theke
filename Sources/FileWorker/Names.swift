import Foundation

public enum Names {
    /// A name macOS accepts, or nil.
    /// The Finder shows ":" as "/", so a new one would look strange there. A name that has one already may keep it.
    public static func check(_ name: String, was old: String = "") -> Trouble? {
        if name.utf8.contains(47), !old.utf8.contains(47) { return .slash }
        if !isPossible(name) || name != old && name.allSatisfy(\.isWhitespace) { return .badName }
        if name.utf8.contains(58), !old.utf8.contains(58) { return .colon }
        return name.utf16.count > 255 ? .tooLong : nil
    }

    /// Looks at the bytes, since "/" with an accent after it is another letter.
    static func isPossible(_ name: String) -> Bool { !name.isEmpty && name != "." && name != ".." && !name.utf8.contains(47) && !name.utf8.contains(0) }

    /// "photo.jpg" becomes "photo copy.jpg", then "photo copy 2.jpg"; beside another item of the same name "photo 2.jpg", then "photo 3.jpg".
    static func next(_ name: String, isFolder: Bool, isCopy: Bool, _ n: Int) -> String {
        let (stem, ending) = split(name, isFolder: isFolder)
        let added = isCopy ? (n == 1 ? " copy" : " copy \(n)") : " \(n + 1)"
        return join(stem, added + ending)
    }
    /// 255 is the most, counted as macOS does; whole letters are left out, never half of one.
    public static func join(_ stem: String, _ ending: String) -> String {
        var short = stem
        while short.utf16.count + ending.utf16.count > 255, !short.isEmpty { short.removeLast() }
        return short + ending
    }
    /// The ending is what follows the last dot, or the last two for ".tar.gz" and the like.
    public static func split(_ name: String, isFolder: Bool) -> (stem: String, ending: String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex, name.distance(from: dot, to: name.endIndex) <= 16, !name[dot...].contains(" ") else { return (name, "") }
        if isFolder, !["app", "bundle", "framework", "pages", "numbers", "key", "rtfd"].contains(name[name.index(after: dot)...].lowercased()) { return (name, "") }
        if let before = name[..<dot].lastIndex(of: "."), before != name.startIndex, name[before..<dot].lowercased() == ".tar" { return (String(name[..<before]), String(name[before...])) }
        return (String(name[..<dot]), String(name[dot...]))
    }

    /// The name itself if it is free, else with a number.
    static func spare(_ name: String, in folder: Folder) throws -> String {
        try folder.facts(name) == nil ? name : free(name, in: folder, isFolder: folder.facts(name)?.kind == .folder, isCopy: false)
    }
    static func free(_ name: String, in folder: Folder, isFolder: Bool, isCopy: Bool) throws -> String {
        for n in 1...9999 {
            let new = next(name, isFolder: isFolder, isCopy: isCopy, n)
            if try folder.facts(new) == nil { return new }
        }
        throw Trouble.taken
    }
}
