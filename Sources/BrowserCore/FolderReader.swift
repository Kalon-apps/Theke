import Darwin
import Foundation

public enum ReadError: Error, Equatable {
    case missing, notAFolder, noPermission, stopped
    /// The archive on the way can't be looked into, and why. Without a reason its names are locked with a password.
    case archive(String, why: String?)
    case other(Int32)

    init(_ number: Int32) {
        switch number {
        case ENOENT: self = .missing
        case ENOTDIR: self = .notAFolder
        case EACCES, EPERM: self = .noPermission
        default: self = .other(number)
        }
    }
}

/// Lists a folder with macOS's bulk call: names, sizes and dates for hundreds of items in one step.
/// It never opens an item, so a file that is only in iCloud stays there.
public enum FolderReader {
    /// `goOn` is asked between steps with the number read so far; false stops the reading.
    public static func read(_ path: String, goOn: (Int) -> Bool = { _ in true }) throws -> Listing {
        Fence.check(path)
        let folder = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard folder >= 0 else { throw ReadError(errno) }
        defer { close(folder) }
        var listing = Listing()
        try read(open: folder, place: 0, into: &listing, keep: { _, _ in true }, goOn: goOn)
        return listing
    }

    /// Only the names, and which of them are folders. In a large tree this is several times faster, because macOS doesn't have to look up
    /// each file. False if the disk doesn't tell the kinds this way. The folder can be read again afterwards.
    static func names(open folder: Int32, each: (UnsafeRawBufferPointer, _ isFolder: Bool) -> Void) -> Bool {
        guard case let copy = dup(folder), copy >= 0 else { return false }
        guard let all = fdopendir(copy) else { close(copy); return false }
        defer { closedir(all); lseek(folder, 0, SEEK_SET) }
        errno = 0
        while let item = readdir(all) {
            let name = UnsafeRawBufferPointer(start: UnsafeRawPointer(item) + MemoryLayout<dirent>.offset(of: \.d_name)!, count: Int(item.pointee.d_namlen))
            if item.pointee.d_type == DT_UNKNOWN { return false }
            if !(name.count <= 2 && name.allSatisfy { $0 == UInt8(ascii: ".") }) { each(name, item.pointee.d_type == DT_DIR) }
        }
        return errno == 0
    }

    static let roomNeeded = 256 * 1024
    /// Reads an open folder and adds what `keep` accepts. `room`: working memory, for those who read many folders.
    static func read(open folder: Int32, place: UInt32, into listing: inout Listing, room: UnsafeMutableRawBufferPointer? = nil,
                     keep: (Entry, UnsafeRawBufferPointer) -> Bool, goOn: (Int) -> Bool) throws {
        var wanted = attrlist()
        wanted.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        wanted.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | Common.error | Common.name | Common.kind | Common.created
            | Common.modified | Common.access | Common.flags | Common.id | Common.added
        wanted.fileattr = attrgroup_t(ATTR_FILE_DATALENGTH)
        let own = room == nil ? UnsafeMutableRawBufferPointer.allocate(byteCount: roomNeeded, alignment: 16) : nil
        defer { own?.deallocate() }
        let buffer = (room ?? own!).baseAddress!, size = (room ?? own!).count
        while true {
            guard goOn(listing.count) else { throw ReadError.stopped }
            let count = getattrlistbulk(folder, &wanted, buffer, size, 0)
            if count == 0 { return }
            if count < 0 {
                if errno == EINTR { continue }
                throw ReadError(errno)
            }
            var record = UnsafeRawPointer(buffer)
            for _ in 0..<count {
                if let (parsed, name) = parse(record, folder: folder) {
                    var entry = parsed
                    entry.place = place
                    if keep(entry, name) { listing.append(entry, name: name) }
                }
                record += Int(record.loadUnaligned(as: UInt32.self))
            }
        }
    }

    private enum Common {
        static let name = attrgroup_t(ATTR_CMN_NAME)
        static let kind = attrgroup_t(ATTR_CMN_OBJTYPE)
        static let created = attrgroup_t(ATTR_CMN_CRTIME)
        static let modified = attrgroup_t(ATTR_CMN_MODTIME)
        static let access = attrgroup_t(ATTR_CMN_ACCESSMASK)
        static let flags = attrgroup_t(ATTR_CMN_FLAGS)
        static let id = attrgroup_t(ATTR_CMN_FILEID)
        static let added = attrgroup_t(ATTR_CMN_ADDEDTIME)
        static let error = attrgroup_t(ATTR_CMN_ERROR)
    }

    /// One record: its length, which values it has, then the values in a fixed order.
    private static func parse(_ record: UnsafeRawPointer, folder: Int32) -> (Entry, UnsafeRawBufferPointer)? {
        var at = record + 4
        func take<T>(_: T.Type) -> T {
            defer { at += (MemoryLayout<T>.size + 3) & ~3 }
            return at.loadUnaligned(as: T.self)
        }
        let has = take(attribute_set_t.self)
        if has.commonattr & Common.error != 0 { _ = take(UInt32.self) }
        guard has.commonattr & Common.name != 0 else { return nil }
        let nameAt = at
        let reference = take(attrreference_t.self)
        let name = UnsafeRawBufferPointer(start: nameAt + Int(reference.attr_dataoffset), count: max(0, Int(reference.attr_length) - 1))
        guard !name.isEmpty else { return nil }

        var entry = Entry()
        let kind = has.commonattr & Common.kind != 0 ? take(UInt32.self) : 0
        if has.commonattr & Common.created != 0 { entry.created = seconds(take(timespec.self)) }
        if has.commonattr & Common.modified != 0 { entry.modified = seconds(take(timespec.self)) }
        let access = has.commonattr & Common.access != 0 ? take(UInt32.self) : 0
        let marks = has.commonattr & Common.flags != 0 ? take(UInt32.self) : 0
        if has.commonattr & Common.id != 0 { entry.id = take(UInt64.self) }
        if has.commonattr & Common.added != 0 { entry.added = seconds(take(timespec.self)) }
        if has.fileattr & attrgroup_t(ATTR_FILE_DATALENGTH) != 0 { entry.size = take(Int64.self) }

        switch kind {
        case VREG.rawValue: if access & 0o111 != 0 { entry.flags.insert(.executable) }
        case VDIR.rawValue: entry.flags.insert(.folder)
        case VLNK.rawValue: link(name, in: folder, &entry)
        case VNON.rawValue: break
        default: entry.flags.insert(.special)
        }
        if marks & UInt32(UF_HIDDEN) != 0 || name[0] == UInt8(ascii: ".") { entry.flags.insert(.hidden) }
        if marks & UInt32(SF_DATALESS) != 0 { entry.flags.insert(.onlyInCloud) }
        if entry.flags.contains(.folder), Packages.isPackage(name) { entry.flags.insert(.package) }
        return (entry, name)
    }

    private static func link(_ name: UnsafeRawBufferPointer, in folder: Int32, _ entry: inout Entry) {
        var target = stat()
        let link = String(decoding: name, as: UTF8.self)
        entry.flags.insert(.link)
        guard fstatat(folder, link, &target, 0) == 0 else { entry.flags.insert(.brokenLink); return }
        if target.st_mode & S_IFMT == S_IFDIR {
            entry.flags.insert(.linkToFolder)
            // The one it leads to has the ending that counts.
            var goal = [UInt8](repeating: 0, count: Int(MAXPATHLEN))
            let count = goal.withUnsafeMutableBytes { readlinkat(folder, link, $0.bindMemory(to: CChar.self).baseAddress!, $0.count) }
            let last = goal.prefix(max(0, count)).split(separator: UInt8(ascii: "/")).last.map(Array.init) ?? []
            if Packages.isPackage(name) || last.withUnsafeBytes(Packages.isPackage) { entry.flags.insert(.package) }
        } else { entry.size = Int64(target.st_size) }
        // Opening the link would fetch its target.
        if target.st_flags & UInt32(SF_DATALESS) != 0 { entry.flags.insert(.onlyInCloud) }
    }

    private static func seconds(_ time: timespec) -> UInt32 { UInt32(clamping: time.tv_sec) }
}

/// Folders that macOS shows as one thing. Asking macOS for each folder would be slow, so the endings are listed here.
enum Packages {
    static let endings: Set<String> = [
        "app", "appex", "bundle", "plugin", "kext", "xpc", "prefpane", "saver", "qlgenerator", "mdimporter", "component", "vst", "vst3",
        "pkg", "mpkg", "rtfd", "pages", "numbers", "key", "band", "logicx", "fcpbundle", "imovielibrary", "photoslibrary", "musiclibrary",
        "tvlibrary", "aplibrary", "theater", "xcodeproj", "xcworkspace", "xcarchive", "playground", "xcassets", "workflow", "action",
        "scptd", "download", "sparsebundle", "docset", "sketch", "graffle", "scriv", "wdgt",
    ]

    static func isPackage(_ name: UnsafeRawBufferPointer) -> Bool {
        guard let dot = name.lastIndex(of: UInt8(ascii: ".")), dot > 0, name.count - dot <= 15 else { return false }
        return endings.contains(String(decoding: name[(dot + 1)...], as: UTF8.self).lowercased())
    }
}
