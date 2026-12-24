import Foundation

public enum Names {
    /// A name macOS accepts, or nil.
    public static func check(_ name: String) -> Trouble? {
        if name.isEmpty || name == "." || name == ".." || name.contains("/") || name.utf8.contains(0) { return .badName }
        return name.utf8.count > 255 ? .tooLong : nil
    }

    /// "photo.jpg" becomes "photo copy.jpg", then "photo copy 2.jpg"; beside another item of the same name "photo 2.jpg", then "photo 3.jpg".
    static func next(_ name: String, isFolder: Bool, isCopy: Bool, _ n: Int) -> String {
        let (stem, ending) = split(name, isFolder: isFolder)
        let added = isCopy ? (n == 1 ? " copy" : " copy \(n)") : " \(n + 1)"
        var short = stem
        // 255 bytes is the most; whole letters are left out, never half of one.
        while short.utf8.count + added.utf8.count + ending.utf8.count > 255, !short.isEmpty { short.removeLast() }
        return short + added + ending
    }
    /// The ending is what follows the last dot, or the last two for ".tar.gz" and the like.
    public static func split(_ name: String, isFolder: Bool) -> (stem: String, ending: String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex, name.distance(from: dot, to: name.endIndex) <= 16, !name[dot...].contains(" ") else { return (name, "") }
        if isFolder, !["app", "bundle", "framework", "pages", "numbers", "key", "rtfd"].contains(name[name.index(after: dot)...].lowercased()) { return (name, "") }
        if let before = name[..<dot].lastIndex(of: "."), before != name.startIndex, name[before..<dot].lowercased() == ".tar" { return (String(name[..<before]), String(name[before...])) }
        return (String(name[..<dot]), String(name[dot...]))
    }

    static func free(_ name: String, in folder: Folder, isFolder: Bool, isCopy: Bool) throws -> String {
        for n in 1...9999 {
            let new = next(name, isFolder: isFolder, isCopy: isCopy, n)
            if try folder.facts(new) == nil { return new }
        }
        throw Trouble.taken
    }
}
