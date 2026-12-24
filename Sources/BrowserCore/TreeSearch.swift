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

    /// Goes level by level, so that what is near is found first. `progress` gets the findings so far
    /// after each folder. `goOn` is asked often; false stops the search. It never follows links.
    public static func run(_ start: String, _ query: Query, _ options: Options = Options(), goOn: @escaping @Sendable () -> Bool = { true },
                           progress: (Result) -> Void = { _ in }) -> Result {
        var result = Result()
        let test = query.names, text = query.inside.map(TextSearch.init), isPlain = !query.needsFiles && !query.hasConditions
        var waiting: [String] = [""]
        var next = 0
        while next < waiting.count {
            let place = waiting[next]
            next += 1
            // Folders that have been read are dropped now and then, so the list doesn't grow without end.
            if next > 4096 { waiting.removeFirst(next); next = 0 }
            guard let folder = open(start, place, isStart: result.foldersRead + result.refused == 0) else { result.refused += 1; continue }
            defer { close(folder) }
            result.foldersRead += 1
            let number = UInt32(result.found.places.count)
            let before = result.found.count
            var scratch: [UInt8] = [], leftOut: [String] = []
            var found = Listing()
            // With conditions the folder is read by itself first, and only what fits goes to the finds.
            if isPlain { swap(&found, &result.found) }
            try? FolderReader.read(open: folder, place: isPlain ? number : 0, into: &found, keep: { entry, name in
                if entry.flags.contains(.hidden), !options.showHidden { return false }
                if entry.flags.contains(.folder), entry.flags.isDisjoint(with: [.onlyInCloud, .package]) {
                    let path = (place.isEmpty ? "" : place + "/") + String(decoding: name, as: UTF8.self)
                    if isLeftOut(start, path) {} else if !options.mayLook(start == "/" ? "/" + path : start + "/" + path) { leftOut.append(path) } else { waiting.append(path) }
                }
                let bytes = name.bindMemory(to: UInt8.self)
                return test.accepts(bytes[...], scratch: &scratch)
            }, goOn: { _ in goOn() })
            if isPlain {
                if found.count > before { found.places.append(place) }
                swap(&found, &result.found)
            } else {
                var fitting = found.entries.indices.filter { query.acceptsConditions(found, $0) }
                if let tag = query.tag, !fitting.isEmpty {
                    let path = (start == "/" ? "" : start) + "/" + (place.isEmpty ? "" : place + "/")
                    fitting.removeAll { i in !goOn() || !Tag.of(path + found.name(i)).contains { $0.name.lowercased().hasPrefix(tag) } }
                }
                if let text { fitting = text.filter(fitting.filter { TextSearch.mayBeText(found.entries[$0]) }, found, folder, goOn: goOn) }
                for i in fitting { result.found.append(found.entries[i], name: found.name(i), in: place) }
            }
            result.leftOut += leftOut
            if !goOn() { return result }
            progress(result)
            if result.found.count >= options.limit { result.reachedLimit = true; return result }
        }
        return result
    }

    static func open(_ start: String, _ place: String, isStart: Bool) -> Int32? {
        if isStart { Fence.check(start) }
        // The start may itself be a link; below it no link is followed.
        let folder = Darwin.open(place.isEmpty ? start : start + "/" + place, O_RDONLY | O_DIRECTORY | O_CLOEXEC | (isStart ? 0 : O_NOFOLLOW))
        return folder >= 0 ? folder : nil
    }

    /// Other disks and copies of the same folders, and the private data of other programs, for which
    /// macOS would ask the user one question after another.
    static func isLeftOut(_ start: String, _ place: String) -> Bool {
        let path = start == "/" ? "/" + place : start + "/" + place
        if ["/Volumes", "/System/Volumes", "/dev", "/net", "/home"].contains(path) { return true }
        return path.hasSuffix("/Library/Containers") || path.hasSuffix("/Library/Group Containers") || path.hasSuffix("/.Trash")
    }
}
