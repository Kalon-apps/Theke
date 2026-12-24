/// Folders that are open inside the list: their items are in the same listing, each with the folder it is in as its place.
extension Listing {
    /// Puts the items of a folder below it. What was there of it before goes.
    public mutating func open(_ folder: String, _ inside: Listing) {
        close(folder)
        isTree = true
        places.append(folder)
        let place = UInt32(places.count - 1), start = UInt32(names.count)
        names += inside.names
        entries += inside.entries.map { entry in
            var entry = entry
            entry.place = place
            entry.nameStart += start
            return entry
        }
    }

    /// Whether there is a folder with this path.
    public func holds(folder: String) -> Bool { entries.indices.contains { entries[$0].flags.contains(.folder) && relativePath($0) == folder } }

    /// Takes the items of a folder out again, and all below them.
    public mutating func close(_ folder: String) {
        let goes = places.map { $0 == folder || $0.hasPrefix(folder + "/") }
        guard goes.contains(true) else { return }
        var new = Listing()
        new.archive = archive
        new.places = places.indices.filter { !goes[$0] }.map { places[$0] }
        new.isTree = new.places.count > 1
        var number = [UInt32](repeating: 0, count: places.count), next: UInt32 = 0
        for i in places.indices where !goes[i] { number[i] = next; next += 1 }
        names.withUnsafeBytes { names in
            for i in entries.indices where !goes[Int(entries[i].place)] {
                var entry = entries[i]
                entry.place = number[Int(entry.place)]
                new.append(entry, name: UnsafeRawBufferPointer(rebasing: names[bytes(i)]))
            }
        }
        self = new
    }

    /// The item each item is under: -1 for those of the folder itself, -2 if its folder is not here. Empty if nothing is open.
    func parents() -> [Int32] {
        guard isTree else { return [] }
        let wanted = Set(places.dropFirst())
        var folder: [String: Int32] = [:]
        for i in entries.indices where entries[i].flags.contains(.folder) {
            let path = relativePath(i)
            if wanted.contains(path) { folder[path] = Int32(i) }
        }
        let above = places.map { $0.isEmpty ? -1 : folder[$0] ?? -2 }
        return entries.map { above[Int($0.place)] }
    }
}

/// How the items of open folders hang together.
struct Branches {
    /// Empty if nothing is open; else for each item the one it is under, or -1.
    let parents: [Int32]
    init(_ listing: Listing) { parents = listing.parents() }
    init() { parents = [] }
    var isEmpty: Bool { parents.isEmpty }

    func top(of item: Int) -> Int {
        var item = item
        while !isEmpty, parents[item] >= 0 { item = Int(parents[item]) }
        return item
    }
    func depth(of item: Int) -> Int {
        var depth = 0, item = item
        while !isEmpty, parents[item] >= 0 { item = Int(parents[item]); depth += 1 }
        return depth
    }

    /// The same order, but what is in a folder follows it.
    func arranged(_ order: [Int32]) -> [Int32] {
        guard !isEmpty else { return order }
        var inside: [Int32: [Int32]] = [:]
        for item in order { inside[parents[Int(item)], default: []].append(item) }
        var out: [Int32] = [], waiting = Array((inside[-1] ?? []).reversed())
        out.reserveCapacity(order.count)
        while let item = waiting.popLast() {
            out.append(item)
            if let below = inside[item] { waiting += below.reversed() }
        }
        return out
    }

    /// Only those that are not under something that is left out. `order` has each item behind the one it is under.
    func without(_ leavesOut: (Int32) -> Bool, _ order: [Int32]) -> [Int32] {
        guard !isEmpty else { return order.filter { !leavesOut($0) } }
        var isOut = [Bool](repeating: false, count: parents.count)
        return order.filter { item in
            let above = parents[Int(item)]
            isOut[Int(item)] = above >= 0 && isOut[Int(above)] || leavesOut(item)
            return !isOut[Int(item)]
        }
    }

    /// What was found, and the folders on the way to it.
    func withFoldersAbove(_ found: [Int32], in order: [Int32]) -> [Int32] {
        guard !isEmpty else { return found }
        var isIn = [Bool](repeating: false, count: parents.count)
        for item in found {
            var item = Int(item)
            while !isIn[item] {
                isIn[item] = true
                guard parents[item] >= 0 else { break }
                item = Int(parents[item])
            }
        }
        return order.filter { isIn[Int($0)] }
    }
}

/// Which folder of the same list each item is in: one that is open there, or one that a search found as well.
struct Kin {
    /// The next folder above that is in the list, or -1. Empty if there is none at all.
    private var up: [Int32] = []
    var isEmpty: Bool { up.isEmpty }

    init(_ listing: Listing) {
        guard listing.places.count > 1 || listing.places.first != "" else { return }
        var folders: [String: Int32] = [:]
        for i in listing.entries.indices where listing.entries[i].flags.contains(.folder) { folders[listing.relativePath(i)] = Int32(i) }
        guard !folders.isEmpty else { return }
        let above = listing.places.map { place -> Int32 in
            var path = place
            while !path.isEmpty {
                if let folder = folders[path] { return folder }
                path = path.lastIndex(of: "/").map { String(path[..<$0]) } ?? ""
            }
            return -1
        }
        guard above.contains(where: { $0 >= 0 }) else { return }
        up = listing.entries.map { above[Int($0.place)] }
    }

    /// The folders above an item, the nearest first.
    func above(_ item: Int) -> some Sequence<Int> {
        sequence(state: item) { (now: inout Int) -> Int? in
            guard !up.isEmpty, up[now] >= 0 else { return nil }
            now = Int(up[now])
            return now
        }
    }
}
