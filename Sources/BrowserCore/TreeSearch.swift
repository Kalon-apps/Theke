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
        var fitting = Listing(), below: [String] = [], leftOut: [String] = []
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
            for (one, place) in zip(looks, places) {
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
    private static let atOnce = 64

    /// Reads one folder: what fits, but for the words in texts, and the folders to go on with.
    private static func look(_ start: String, _ place: String, _ query: Query, _ options: Options, _ room: UnsafeMutableRawBufferPointer, _ goOn: @escaping @Sendable () -> Bool) -> Look {
        var look = Look(), scratch: [UInt8] = []
        guard let folder = open(start, place, isStart: place.isEmpty) else { return look }
        look.folder = folder
        let path = (start == "/" ? "" : start) + "/" + (place.isEmpty ? "" : place + "/")
        try? FolderReader.read(open: folder, place: 0, into: &look.fitting, room: room, keep: { entry, name in
            if entry.flags.contains(.hidden), !options.showHidden { return false }
            if entry.flags.contains(.folder), entry.flags.isDisjoint(with: [.onlyInCloud, .package]) {
                let name = String(decoding: name, as: UTF8.self), below = place.isEmpty ? name : place + "/" + name
                if isLeftOut(path + name) {} else if options.mayLook(path + name) { look.below.append(below) } else { look.leftOut.append(below) }
            }
            return query.names.accepts(name.bindMemory(to: UInt8.self)[...], scratch: &scratch)
        }, goOn: { _ in goOn() })
        if query.hasConditions || query.needsFiles {
            let all = look.fitting
            look.fitting = all.only(all.entries.indices.filter { i in
                query.acceptsConditions(all, i) && (query.inside == nil || TextSearch.mayBeText(all.entries[i]))
                    && (query.tag.map { tag in goOn() && Tag.of(path + all.name(i)).contains { $0.name.lowercased().hasPrefix(tag) } } ?? true)
            })
        }
        return look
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
