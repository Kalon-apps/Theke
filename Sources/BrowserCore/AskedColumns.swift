import Darwin

/// What stands in the columns that need a question of their own to the disk. Never on the main thread.
public enum AskedColumns {
    /// `mayLook`: macOS would not ask the user about it.
    public static func of(_ path: String, _ columns: Set<Settings.Column>, showHidden: Bool, mayLook: Bool) -> [Settings.Column: String] {
        Fence.check(path)
        var all: [Settings.Column: String] = [:], s = stat()
        guard lstat(path, &s) == 0 else { return all }
        if columns.contains(.permissions) { all[.permissions] = permissions(s.st_mode) }
        if columns.contains(.owner) { all[.owner] = getpwuid(s.st_uid).map { String(cString: $0.pointee.pw_name) } ?? String(s.st_uid) }
        guard mayLook else { return all }
        if columns.contains(.tags) { all[.tags] = Tag.of(path).map(\.name).joined(separator: ", ") }
        // A folder that is only in iCloud would be fetched by looking.
        if columns.contains(.items), s.st_mode & S_IFMT == S_IFDIR, s.st_flags & UInt32(SF_DATALESS) == 0 { all[.items] = items(path, showHidden).map(Wording.grouped) }
        return all
    }
    /// As `ls -l` writes them, without what kind of item it is.
    static func permissions(_ mode: mode_t) -> String {
        let letters = Array("rwxrwxrwx")
        var all = letters.indices.map { mode & (0o400 >> UInt16($0)) != 0 ? letters[$0] : "-" }
        for (at, bit, letter) in [(2, mode_t(S_ISUID), "s"), (5, mode_t(S_ISGID), "s"), (8, mode_t(S_ISVTX), "t")] where mode & bit != 0 { all[at] = Character(all[at] == "x" ? letter : letter.uppercased()) }
        return String(all)
    }
    /// How many stand in the list when the folder is opened. Nil if it can't be read.
    private static func items(_ path: String, _ showHidden: Bool) -> Int? {
        let folder = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard folder >= 0 else { return nil }
        defer { close(folder) }
        var count = 0, nothing = Listing()
        guard (try? FolderReader.read(open: folder, place: 0, into: &nothing, keep: { entry, _ in
            if showHidden || !entry.flags.contains(.hidden) { count += 1 }
            return false
        }, goOn: { _ in true })) != nil else { return nil }
        return count
    }
}
