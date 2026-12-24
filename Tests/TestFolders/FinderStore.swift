import Foundation

/// A `.DS_Store` as the Finder writes it in the Trash: for each item the folder it was in ("ptbL") and its old name ("ptbN").
public enum FinderStore {
    public static func putBack(_ items: [(name: String, folder: String, old: String)]) -> Data {
        var bytes = [UInt8](repeating: 0, count: 8192)
        func put(_ value: Int, at: Int) { for i in 0..<4 { bytes[at + i] = UInt8(truncatingIfNeeded: value >> (24 - 8 * i)) } }
        func text(_ s: String) -> [UInt8] { number(s.utf16.count) + s.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xff)] } }
        func number(_ n: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: n >> (24 - 8 * $0)) } }
        // Where a block is, counted from the fourth byte: its place, and in the last five bits the power of two that is its size.
        let root = 2048, master = 32, leaf = 4096
        put(1, at: 0); bytes.replaceSubrange(4..<8, with: Array("Bud1".utf8)); put(root, at: 8); put(2048, at: 12); put(root, at: 16)
        put(3, at: root + 4)
        for (i, address) in [root | 11, master | 5, leaf | 12].enumerated() { put(address, at: root + 12 + 4 * i) }
        var at = root + 12 + 1024
        put(1, at: at); bytes[at + 4] = 4; bytes.replaceSubrange((at + 5)..<(at + 9), with: Array("DSDB".utf8)); put(1, at: at + 9)
        put(2, at: master + 4)
        var records: [UInt8] = []
        for item in items { for (id, value) in [("ptbL", item.folder), ("ptbN", item.old)] { records += text(item.name) + Array((id + "ustr").utf8) + text(value) } }
        at = leaf + 4
        put(0, at: at); put(items.count * 2, at: at + 4)
        bytes.replaceSubrange((at + 8)..<(at + 8 + records.count), with: records)
        return Data(bytes)
    }
}
