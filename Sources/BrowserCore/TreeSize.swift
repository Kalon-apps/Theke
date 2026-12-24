import Darwin

/// How much is in a folder and in everything below it.
public struct TreeSize: Equatable, Sendable {
    public var bytes: Int64 = 0
    public var items = 0
    /// Folders that were not looked into, because macOS doesn't allow it or would have asked the user.
    public var leftOut = 0
    public init(bytes: Int64 = 0, items: Int = 0, leftOut: Int = 0) { (self.bytes, self.items, self.leftOut) = (bytes, items, leftOut) }
    public static func + (a: TreeSize, b: TreeSize) -> TreeSize { TreeSize(bytes: a.bytes + b.bytes, items: a.items + b.items, leftOut: a.leftOut + b.leftOut) }

    /// Follows no links and goes to no other disk. Nil if it was stopped. `progress` gets the sum so far after each folder.
    public static func of(_ start: String, mayLook: (String) -> Bool = { _ in true }, goOn: () -> Bool = { true }, progress: (TreeSize) -> Void = { _ in }) -> TreeSize? {
        var sum = TreeSize(), waiting = [""], disk: dev_t?
        let whole = start == "/" ? "/" : start + "/"
        guard mayLook(start) else { return TreeSize(leftOut: 1) }
        while let place = waiting.popLast() {
            guard goOn() else { return nil }
            guard let folder = TreeSearch.open(start, place, isStart: disk == nil) else { sum.leftOut += 1; if disk == nil { return sum }; continue }
            defer { close(folder) }
            var s = stat()
            guard fstat(folder, &s) == 0, disk == nil || disk == s.st_dev else { continue }
            disk = s.st_dev
            var nothing = Listing()
            do {
                try FolderReader.read(open: folder, place: 0, into: &nothing, keep: { entry, name in
                    sum.items += 1
                    if !entry.flags.contains(.folder) { if entry.flags.isDisjoint(with: [.link, .special]) { sum.bytes += entry.size } }
                    else if !entry.flags.contains(.onlyInCloud) {
                        let path = (place.isEmpty ? "" : place + "/") + String(decoding: name, as: UTF8.self)
                        if TreeSearch.isLeftOut(whole + path) || !mayLook(whole + path) { sum.leftOut += 1 } else { waiting.append(path) }
                    }
                    return false
                }, goOn: { _ in goOn() })
            } catch ReadError.stopped { return nil } catch { sum.leftOut += 1 }
            progress(sum)
        }
        return sum
    }
}
