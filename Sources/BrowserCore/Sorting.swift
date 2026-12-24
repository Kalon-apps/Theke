import Foundation

/// How a folder is ordered.
public struct Sort: Equatable, Codable, Sendable {
    public enum Key: String, CaseIterable, Codable, Sendable { case name, kind, size, changed, created, added }
    public var key: Key
    public var reversed: Bool
    public var foldersFirst: Bool
    public var hiddenLast: Bool
    public init(key: Key = .name, reversed: Bool = false, foldersFirst: Bool = true, hiddenLast: Bool = false) {
        self.key = key
        self.reversed = reversed
        self.foldersFirst = foldersFirst
        self.hiddenLast = hiddenLast
    }
}

extension Sort {
    /// Positions of the items of `listing` in this order. `folderSizes` has one for each item, if any were measured.
    public func order(_ listing: Listing, _ folderSizes: [Int64] = []) -> [Int32] {
        var order = Sort.byName(listing)
        // Kinds are compared by the place of their name in the alphabet.
        let kinds: [Int64] = key == .kind ? Sort.kindRanks(listing) : []
        func value(_ i: Int32) -> Int64 {
            let e = listing.entries[Int(i)]
            switch key {
            case .name: return 0
            case .kind: return kinds[Int(i)]
            // Folders that were not measured stay in the order of their names.
            case .size: return e.flags.contains(.folder) ? folderSizes.isEmpty ? -1 : folderSizes[Int(i)] : e.size
            case .changed: return Int64(e.modified)
            case .created: return Int64(e.created)
            case .added: return Int64(e.added)
            }
        }
        /// What stays in place when the order is turned around.
        func group(_ i: Int32) -> Int64 {
            let e = listing.entries[Int(i)]
            let hidden = hiddenLast && e.flags.contains(.hidden)
            let file = foldersFirst && !e.opensAsFolder
            return (hidden ? 2 : 0) + (file ? 1 : 0)
        }
        if key == .name, reversed { order.reverse() }
        struct Item { var group: Int64, value: Int64, rank: Int32, index: Int32 }
        var items = order.enumerated().map { Item(group: group($1), value: value($1), rank: Int32($0), index: $1) }
        let backwards = reversed && key != .name
        items.sort { a, b in
            if a.group != b.group { return a.group < b.group }
            if a.value != b.value { return backwards ? a.value > b.value : a.value < b.value }
            return a.rank < b.rank
        }
        for i in items.indices { order[i] = items[i].index }
        return order
    }

    /// Names as people order them: "file 9" before "file 10", capitals and accents ignored.
    /// Each name becomes bytes once, so that comparing two is a single quick step.
    static func byName(_ listing: Listing) -> [Int32] {
        struct Key { var start: UInt32, count: UInt32, head: UInt64 }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(listing.names.count + listing.count * 2)
        var keys: [Key] = []
        keys.reserveCapacity(listing.count)
        var scratch: [UInt8] = []
        listing.names.withUnsafeBufferPointer { names in
            for i in 0..<listing.count {
                let start = bytes.count
                Folding.fold(names[listing.bytes(i)], { append($0, to: &bytes) }, scratch: &scratch)
                var head: UInt64 = 0
                for j in 0..<8 { head = head << 8 | (start + j < bytes.count ? UInt64(bytes[start + j]) : 0) }
                keys.append(Key(start: UInt32(start), count: UInt32(bytes.count - start), head: head))
            }
        }
        var order = (0..<Int32(listing.count)).map { $0 }
        bytes.withUnsafeBufferPointer { bytes in
            keys.withUnsafeBufferPointer { keys in
                listing.names.withUnsafeBufferPointer { names in
                    order.sort { a, b in
                        let x = keys[Int(a)], y = keys[Int(b)]
                        if x.head != y.head { return x.head < y.head }
                        let first = compare(bytes, Int(x.start), Int(x.count), Int(y.start), Int(y.count))
                        if first != 0 { return first < 0 }
                        // "Readme" and "readme": the bytes themselves decide, so that the order is always the same.
                        let p = listing.bytes(Int(a)), q = listing.bytes(Int(b))
                        let second = compare(names, p.lowerBound, p.count, q.lowerBound, q.count)
                        return second != 0 ? second < 0 : a < b
                    }
                }
            }
        }
        return order
    }

    private static func compare(_ all: UnsafeBufferPointer<UInt8>, _ a: Int, _ aCount: Int, _ b: Int, _ bCount: Int) -> Int {
        guard aCount > 0, bCount > 0 else { return aCount - bCount }
        let c = Int(memcmp(all.baseAddress! + a, all.baseAddress! + b, min(aCount, bCount)))
        return c != 0 ? c : aCount - bCount
    }

    /// A number becomes "1", its count of digits, then the digits, so that longer numbers come later.
    private static func append(_ name: UnsafeBufferPointer<UInt8>, to bytes: inout [UInt8]) {
        let zero = UInt8(ascii: "0"), nine = UInt8(ascii: "9")
        var i = 0
        while i < name.count {
            guard name[i] >= zero, name[i] <= nine else { bytes.append(name[i]); i += 1; continue }
            var first = i
            while first < name.count, name[first] == zero { first += 1 }
            var end = first
            while end < name.count, name[end] >= zero, name[end] <= nine { end += 1 }
            bytes.append(UInt8(ascii: "1"))
            bytes.append(UInt8(min(255, end - first)))
            bytes.append(contentsOf: name[first..<end])
            i = end
        }
    }

    private static func kindRanks(_ listing: Listing) -> [Int64] {
        var names: [String] = []
        var number: [String: Int] = [:]
        let each = (0..<listing.count).map { i -> Int in
            let name = Kind.of(listing, i).name
            if let n = number[name] { return n }
            number[name] = names.count
            names.append(name)
            return names.count - 1
        }
        var rank = [Int64](repeating: 0, count: names.count)
        for (place, n) in names.indices.sorted(by: { names[$0].lowercased() < names[$1].lowercased() }).enumerated() { rank[n] = Int64(place) }
        return each.map { rank[$0] }
    }
}
