/// What is known of one item in a folder. 40 bytes, so that 100,000 of them stay small.
public struct Entry: Equatable, Sendable {
    public struct Flags: OptionSet, Sendable {
        public let rawValue: UInt16
        public init(rawValue: UInt16) { self.rawValue = rawValue }
        public static let folder = Flags(rawValue: 1)
        public static let link = Flags(rawValue: 2)
        /// A link whose target is a folder.
        public static let linkToFolder = Flags(rawValue: 4)
        public static let brokenLink = Flags(rawValue: 8)
        public static let hidden = Flags(rawValue: 16)
        /// The contents are only in iCloud. Nothing may open this file just to look at it.
        public static let onlyInCloud = Flags(rawValue: 32)
        public static let executable = Flags(rawValue: 64)
        /// Neither a file, a folder nor a link: a socket, a pipe or a device. Opening one could wait forever.
        public static let special = Flags(rawValue: 128)
        /// A folder that macOS shows as one thing, such as a program.
        public static let package = Flags(rawValue: 256)
    }

    public var id: UInt64 = 0
    public var size: Int64 = 0
    var nameStart: UInt32 = 0
    /// Seconds since 1970; 0 means unknown.
    public var modified: UInt32 = 0
    public var created: UInt32 = 0
    public var added: UInt32 = 0
    /// Index into `Listing.places`: the folder below the start in which a search found it.
    public var place: UInt32 = 0
    var nameLength: UInt16 = 0
    public var flags: Flags = []

    /// A folder one can go into with a key or a double click.
    public var opensAsFolder: Bool {
        !flags.contains(.package) && (flags.contains(.folder) || flags.contains(.linkToFolder))
    }
    /// A plain file whose contents may be read for a preview.
    public var isReadableFile: Bool { flags.isDisjoint(with: [.folder, .onlyInCloud, .special, .brokenLink, .linkToFolder]) }
}

extension Entry {
    /// For what doesn't come from a disk.
    public init(id: UInt64, size: Int64, modified: UInt32, created: UInt32, flags: Flags) {
        self.init(id: id, size: size, nameStart: 0, modified: modified, created: created, flags: flags)
    }
}

/// The items of one folder, packed: all names in one block of bytes, one small record for each item.
public struct Listing: Equatable, Sendable {
    public internal(set) var entries: [Entry] = []
    var names: [UInt8] = []
    /// Only filled by a search and by folders that are open inside the list: folders relative to the start, "" for the start itself.
    public internal(set) var places: [String] = [""]

    /// The archive that these are in; nil for a folder on a disk.
    public var archive: String?
    /// The places are folders that are open inside the list, and not where a search found something.
    public internal(set) var isTree = false

    public init() {}

    public var count: Int { entries.count }

    func bytes(_ i: Int) -> Range<Int> {
        let e = entries[i]
        return Int(e.nameStart)..<Int(e.nameStart) + Int(e.nameLength)
    }

    public func name(_ i: Int) -> String { String(decoding: names[bytes(i)], as: UTF8.self) }

    /// The name with the folder a search found it in, relative to where the search began.
    public func relativePath(_ i: Int) -> String {
        let place = places[Int(entries[i].place)]
        return place.isEmpty ? name(i) : place + "/" + name(i)
    }

    /// Letters after the last dot, in lower case; "" without one or for names such as ".profile".
    public func fileExtension(_ i: Int) -> String {
        let all = bytes(i)
        guard let dot = names[all].lastIndex(of: UInt8(ascii: ".")), dot > all.lowerBound, dot + 1 < all.upperBound else { return "" }
        return String(decoding: names[(dot + 1)..<all.upperBound], as: UTF8.self).lowercased()
    }

    /// Found by a search in that folder below the start.
    public mutating func append(_ entry: Entry, name: String, in place: String) {
        if places.last != place { places.append(place) }
        var entry = entry
        entry.place = UInt32(places.count - 1)
        append(entry, name: name)
    }
    /// All that a search found in one folder below the start.
    mutating func append(all other: Listing, in place: String) {
        guard other.count > 0 else { return }
        if places.last != place { places.append(place) }
        let shift = UInt32(names.count), number = UInt32(places.count - 1)
        names += other.names
        entries.reserveCapacity(entries.count + other.count)
        for var entry in other.entries { entry.nameStart += shift; entry.place = number; entries.append(entry) }
    }
    /// The same without the others, and without their names.
    func only(_ items: [Int]) -> Listing {
        guard items.count < count else { return self }
        var new = Listing()
        names.withUnsafeBytes { all in for i in items { new.append(entries[i], name: UnsafeRawBufferPointer(rebasing: all[bytes(i)])) } }
        return new
    }
    mutating func append(_ entry: Entry, name: UnsafeRawBufferPointer) {
        var e = entry
        e.nameStart = UInt32(names.count)
        e.nameLength = UInt16(name.count)
        names.append(contentsOf: name)
        entries.append(e)
    }

    /// For tests and for lists that do not come from a disk.
    public mutating func append(_ entry: Entry, name: String) {
        var name = name
        name.withUTF8 { append(entry, name: UnsafeRawBufferPointer($0)) }
    }
}
