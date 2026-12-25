import Darwin
import Foundation

/// Where things go instead of being deleted. Returns where the item is now.
public protocol TrashCan: Sendable {
    func put(_ path: String) throws -> String
    /// Whether the disk of that folder has one, as far as can be said beforehand.
    func isThere(for folder: String) -> Bool
    /// The folder that an item of this path goes to. Only asked for what the administrator puts there.
    func folder(for path: String) throws -> String
}
extension TrashCan {
    public func isThere(for folder: String) -> Bool { true }
    public func folder(for path: String) throws -> String { throw Trouble.noTrash }
}

/// The Trash of macOS. Tests never use it.
public struct MacTrash: TrashCan {
    public init() {}
    public func isThere(for folder: String) -> Bool {
        (try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: URL(fileURLWithPath: folder), create: false)) != nil
    }
    public func folder(for path: String) throws -> String {
        guard let url = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: URL(fileURLWithPath: path, isDirectory: false), create: true) else { throw Trouble.noTrash }
        return url.path
    }
    public func put(_ path: String) throws -> String {
        var place: NSURL?
        do { try FileManager.default.trashItem(at: URL(fileURLWithPath: path, isDirectory: false), resultingItemURL: &place) } catch let error as NSError {
            if error.domain == NSCocoaErrorDomain, error.code == NSFeatureUnsupportedError { throw Trouble.noTrash }
            if let below = error.userInfo[NSUnderlyingErrorKey] as? NSError, below.domain == NSPOSIXErrorDomain { throw Trouble(Int32(below.code)) }
            switch error.code {
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError: throw Trouble.notThere
            case NSFileWriteNoPermissionError, NSFileReadNoPermissionError: throw Trouble.noPermission
            case NSFileWriteVolumeReadOnlyError: throw Trouble.readOnly
            default: throw Trouble.noTrash
            }
        }
        guard let path = place?.path else { throw Trouble.noTrash }
        return path
    }
}

/// The Trash folders: the one in Home, and ".Trashes/<user>" of other disks.
public enum Trash {
    public struct Contents: Equatable, Sendable {
        public var paths: [String] = []
        public var size: Int64 = 0
        /// Folders that macOS doesn't let us read.
        public var closed: [String] = []
        /// What can only be deleted after a yes.
        public var held = Held()
    }
    public static func inHome(_ home: String) -> String { home + "/.Trash" }
    public static func onDisk(_ disk: String) -> String { disk + "/.Trashes/\(getuid())" }
    /// Whether this folder is a Trash itself.
    public static func holds(_ folder: String, home: String) -> Bool { folder == inHome(home) || folder.hasSuffix("/.Trashes/\(getuid())") }
    /// Whether this lies in a Trash, however deep.
    public static func contains(_ path: String, home: String) -> Bool { path.hasPrefix(inHome(home) + "/") || path.contains("/.Trashes/\(getuid())/") }

    /// Whether the folders from the top of a disk lead to a place on it. What is not there yet leads nowhere else.
    private static func staysOn(_ top: String, _ parts: [String]) -> Bool {
        var path = top
        for part in parts {
            path += "/" + part
            var s = stat()
            guard lstat(path, &s) == 0 else { return true }
            if s.st_mode & S_IFMT != S_IFDIR { return false }
        }
        return true
    }

    /// Where the Finder's notes in a Trash folder say that things were, by their names in it.
    static func notes(in trash: String) -> [String: String] {
        guard let folder = try? Folder(trash) else { return [:] }
        let file = openat(folder.descriptor, ".DS_Store", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return [:] }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        guard let data = try? handle.read(upToCount: 16 << 20) else { return [:] }
        // The notes of another disk count from its top, and lead nowhere else.
        let top = trash.range(of: "/.Trashes/", options: .backwards).map { String(trash[..<$0.lowerBound]) } ?? ""
        var store = StoreFile(data)
        store.read()
        return store.folders.reduce(into: [:]) { found, one in
            let (name, from) = (one.key, one.value)
            var parts = from.split(separator: "/").map(String.init)
            if parts.starts(with: ["System", "Volumes", "Data"]) { parts.removeFirst(3) }
            let old = store.names[name] ?? name
            guard !parts.contains(".."), !parts.contains("."), Names.check(old, was: old) == nil else { return }
            // Nor through a link on it.
            guard top.isEmpty || staysOn(top, parts) else { return }
            found[name] = ([top] + parts + [old]).joined(separator: "/")
        }
    }
}

/// As much of a ".DS_Store" as says where things in the Trash were: blocks in a file, and in them a tree of records
/// "name, what, value". Everything is checked against the length; what doesn't fit ends the reading.
struct StoreFile {
    private let bytes: [UInt8]
    private var at = 0
    private var blocks: [Int] = []
    private var seen: Set<Int> = []
    /// "ptbL", the folder from the top of the disk, and "ptbN", the old name; by the name in the Trash.
    private(set) var folders: [String: String] = [:], names: [String: String] = [:]
    struct Broken: Error {}

    init(_ data: Data) { bytes = [UInt8](data) }

    mutating func read() { try? readAll() }

    private mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
        guard count >= 0, at >= 0, at <= bytes.count - count else { throw Broken() }
        defer { at += count }
        return bytes[at..<(at + count)]
    }
    private mutating func number() throws -> Int { try take(4).reduce(0) { $0 << 8 | Int($1) } }
    private mutating func text() throws -> String {
        let count = try number()
        guard count <= 1024 else { throw Broken() }
        let pairs = Array(try take(2 * count))
        return String(decoding: (0..<count).map { UInt16(pairs[2 * $0]) << 8 | UInt16(pairs[2 * $0 + 1]) }, as: UTF16.self)
    }
    /// An address is the place of a block, and in its last five bits the power of two that is its size. Places count from the fourth byte.
    private mutating func go(toBlock number: Int) throws {
        guard blocks.indices.contains(number) else { throw Broken() }
        at = (blocks[number] & ~0x1f) + 4
    }

    private mutating func readAll() throws {
        guard try number() == 1, try take(4).elementsEqual("Bud1".utf8) else { throw Broken() }
        at = try number() + 4
        let count = try number()
        _ = try number()
        guard count <= 1 << 16 else { throw Broken() }
        let table = at
        blocks = try (0..<count).map { _ in try number() }
        at = table + (count + 255) / 256 * 256 * 4
        for _ in 0..<min(try number(), 16) {
            let name = try take(Int(try take(1).first!)), block = try number()
            guard name.elementsEqual("DSDB".utf8) else { continue }
            try go(toBlock: block)
            return try node(try number(), depth: 0)
        }
    }
    /// A node of the tree: its records, and before each and after the last a node below, unless it is a leaf.
    private mutating func node(_ block: Int, depth: Int) throws {
        guard depth < 16, seen.insert(block).inserted else { throw Broken() }
        try go(toBlock: block)
        let last = try number(), count = try number()
        for _ in 0..<count {
            if last != 0 {
                let below = try number(), here = at
                try node(below, depth: depth + 1)
                at = here
            }
            try record()
        }
        if last != 0 { try node(last, depth: depth + 1) }
    }
    private mutating func record() throws {
        let name = try text(), what = String(decoding: try take(4), as: UTF8.self)
        switch String(decoding: try take(4), as: UTF8.self) {
        case "long", "shor", "type": _ = try take(4)
        case "bool": _ = try take(1)
        case "comp", "dutc": _ = try take(8)
        case "blob": _ = try take(try number())
        case "ustr":
            let value = try text()
            if what == "ptbL" { folders[name] = value }
            if what == "ptbN" { names[name] = value }
        default: throw Broken()
        }
    }
}
