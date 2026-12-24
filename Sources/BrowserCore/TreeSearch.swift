import Darwin
import Foundation

/// Finds names in a folder and everything below it. No index: it walks the folders with the same quick call.
public enum TreeSearch {
    public struct Options: Sendable {
        public var showHidden = false
        /// After this many the search stops; nobody reads further.
        public var limit = 10_000
        /// Says which folders below the start may be read.
        public var mayLook: @Sendable (String) -> Bool = { _ in true }
        public init(showHidden: Bool = false, limit: Int = 10_000, mayLook: @escaping @Sendable (String) -> Bool = { _ in true }) {
            self.mayLook = mayLook
            self.showHidden = showHidden
            self.limit = limit
        }
    }

    public struct Result: Sendable {
        public var found = Listing()
        public var foldersRead = 0
        /// Folders that macOS did not let us read.
        public var refused = 0
        public var reachedLimit = false
        /// Folders that were not read because `mayLook` said no.
        public var leftOut: [String] = []
        public init() {}
    }

    /// What came out of one folder.
    private struct Look {
        var fitting = Listing(), below: [String] = [], leftOut: [String] = [], isPassedBy = false
        /// Still open while texts are read; -1 if macOS did not let us in.
        var folder: Int32 = -1
    }

    /// Goes level by level, so that what is near is found first. Several folders are read at the same time, but the finds
    /// keep the order of the folders. `progress` gets the findings so far now and then. `goOn` is asked often, by several at once;
    /// false stops the search. It never follows links.
    public static func run(_ start: String, _ query: Query, _ options: Options = Options(), goOn: @escaping @Sendable () -> Bool = { true },
                           progress: (Result) -> Void = { _ in }) -> Result {
        var result = Result()
        let text = query.inside.map(TextSearch.init)
        var waiting: [String] = [""]
        var next = 0
        while next < waiting.count {
            // Folders that have been read are dropped now and then, so the list doesn't grow without end.
            if next > 4096 { waiting.removeFirst(next); next = 0 }
            let places = Array(waiting[next..<min(waiting.count, next + atOnce)])
            next += places.count
            var looks = [Look](repeating: Look(), count: places.count)
            looks.withUnsafeMutableBufferPointer { looks in
                nonisolated(unsafe) let looks = looks
                Several.each(places.count, goOn) { i, room in looks[i] = look(start, places[i], query, options, room, goOn) }
            }
            defer { for one in looks where one.folder >= 0 { close(one.folder) } }
            if let text { text.filter(&looks, listing: \.fitting, folder: \.folder, goOn: goOn) }
            for (one, place) in zip(looks, places) where !one.isPassedBy {
                if one.folder < 0 { result.refused += 1; continue }
                result.foldersRead += 1
                result.found.append(all: one.fitting, in: place)
                result.leftOut += one.leftOut
                waiting += one.below
                if result.found.count >= options.limit { break }
            }
            if !goOn() { return result }
            progress(result)
            if result.found.count >= options.limit { result.reachedLimit = true; return result }
        }
        return result
    }
    /// So many folders are open at once.
    private static let atOnce = 128

    /// Reads one folder: what fits, but for the words in texts, and the folders to go on with.
    private static func look(_ start: String, _ place: String, _ query: Query, _ options: Options, _ room: UnsafeMutableRawBufferPointer, _ goOn: @escaping @Sendable () -> Bool) -> Look {
        var look = Look(), scratch: [UInt8] = []
        let path = (start == "/" ? "" : start) + "/" + (place.isEmpty ? "" : place + "/")
        look.isPassedBy = !place.isEmpty && isPassedBy(path, options)
        guard !look.isPassedBy, let folder = open(start, place, isStart: place.isEmpty) else { return look }
        look.folder = folder
        func fits(_ name: UnsafeRawBufferPointer) -> Bool { query.names.accepts(name.bindMemory(to: UInt8.self)[...], scratch: &scratch) }
        func isShown(_ name: UnsafeRawBufferPointer) -> Bool { options.showHidden || name.first != UInt8(ascii: ".") }
        func add(folder name: UnsafeRawBufferPointer) {
            guard isShown(name), !Packages.isPackage(name) else { return }
            let name = String(decoding: name, as: UTF8.self), below = place.isEmpty ? name : place + "/" + name
            if isLeftOut(path + name) {} else if options.mayLook(path + name) { look.below.append(below) } else { look.leftOut.append(below) }
        }
        // First the names alone. Only where one of them fits is the rest read too.
        var hasFit = false, knowsFolders = false
        if !query.names.acceptsAll, goOn() {
            knowsFolders = FolderReader.names(open: folder) { name, isFolder in
                if isFolder { add(folder: name) }
                if !hasFit, isShown(name), fits(name) { hasFit = true }
            }
            if knowsFolders, !hasFit { return look }
            if !knowsFolders { (look.below, look.leftOut) = ([], []) }
        }
        var fitting = Listing()
        try? FolderReader.read(open: folder, place: 0, into: &fitting, room: room, keep: { entry, name in
            if !knowsFolders, entry.flags.contains(.folder) { add(folder: name) }
            return (options.showHidden || !entry.flags.contains(.hidden)) && fits(name)
        }, goOn: { _ in goOn() })
        if query.hasConditions || query.needsFiles {
            fitting = fitting.only(fitting.entries.indices.filter { i in
                query.acceptsConditions(fitting, i) && (query.inside == nil || TextSearch.mayBeText(fitting.entries[i]))
                    && (query.tag.map { tag in goOn() && Tag.of(path + fitting.name(i)).contains { $0.name.lowercased().hasPrefix(tag) } } ?? true)
            })
        }
        look.fitting = fitting
        return look
    }

    /// A folder that macOS hides, or whose contents are only in iCloud: looking into it would fetch them.
    private static func isPassedBy(_ path: String, _ options: Options) -> Bool {
        var s = stat()
        guard lstat(String(path.dropLast()), &s) == 0 else { return false }
        return s.st_flags & UInt32(SF_DATALESS) != 0 || !options.showHidden && s.st_flags & UInt32(UF_HIDDEN) != 0
    }
    static func open(_ start: String, _ place: String, isStart: Bool) -> Int32? {
        if isStart { Fence.check(start) }
        // The start may itself be a link; below it no link is followed.
        let folder = Darwin.open(place.isEmpty ? start : start + "/" + place, O_RDONLY | O_DIRECTORY | O_CLOEXEC | (isStart ? 0 : O_NOFOLLOW))
        return folder >= 0 ? folder : nil
    }

    /// Other disks and copies of the same folders, and the private data of other programs, for which
    /// macOS would ask the user one question after another.
    static func isLeftOut(_ path: String) -> Bool {
        if ["/Volumes", "/System/Volumes", "/dev", "/net", "/home"].contains(path) { return true }
        return path.hasSuffix("/Library/Containers") || path.hasSuffix("/Library/Group Containers") || path.hasSuffix("/.Trash")
    }
}
