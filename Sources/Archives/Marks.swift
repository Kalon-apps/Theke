/// Tags, the icon and other marks of a file have no place in an archive. macOS writes them into a file of their own beside it, named "._name", in a form called AppleDouble.
public enum Marks {
    public typealias Mark = (name: String, value: [UInt8])
    private static let icon = "com.apple.FinderInfo", fork = "com.apple.ResourceFork"
    /// Where in the file the notes begin, after the head with two parts and the 32 bytes for the Finder.
    private static let finder = 50, notes = 84, list = 120

    public static func pack(_ marks: [Mark]) -> [UInt8] {
        let others = marks.filter { $0.name != icon && $0.name != fork }, resources = marks.first { $0.name == fork }?.value ?? []
        func room(_ m: Mark) -> Int { (11 + m.name.utf8.count + 1 + 3) & ~3 }
        let start = list + others.reduce(0) { $0 + room($1) }, end = start + others.reduce(0) { $0 + $1.value.count }
        var out: [UInt8] = []
        func add(_ number: Int, _ bytes: Int = 4) { for i in (0..<bytes).reversed() { out.append(UInt8(truncatingIfNeeded: number >> (i * 8))) } }
        add(0x0005_1607); add(0x0002_0000)
        out += Array("Mac OS X        ".utf8)
        add(2, 2)
        add(9); add(finder); add(end - finder)
        add(2); add(end); add(resources.count)
        let info = marks.first { $0.name == icon }?.value ?? []
        out += (info + [UInt8](repeating: 0, count: 32)).prefix(32)
        add(0, 2)
        out += Array("ATTR".utf8)
        add(0); add(end); add(start); add(end - start); add(0); add(0); add(0); add(0, 2); add(others.count, 2)
        var place = start
        for m in others {
            add(place); add(m.value.count); add(0, 2)
            out.append(UInt8(truncatingIfNeeded: m.name.utf8.count + 1))
            out += Array(m.name.utf8)
            out += [UInt8](repeating: 0, count: room(m) - 11 - m.name.utf8.count)
            place += m.value.count
        }
        for m in others { out += m.value }
        return out + resources
    }

    /// Nil if it is something else. Nothing it says about places and lengths is trusted.
    public static func unpack(_ bytes: [UInt8]) -> [Mark]? {
        func number(_ at: Int, _ count: Int = 4) -> Int? {
            guard at >= 0, at <= bytes.count - count else { return nil }
            return bytes[at..<(at + count)].reduce(0) { $0 << 8 | Int($1) }
        }
        func piece(_ at: Int, _ count: Int) -> [UInt8]? { at >= 0 && count >= 0 && at <= bytes.count && count <= bytes.count - at ? Array(bytes[at..<(at + count)]) : nil }
        guard number(0) == 0x0005_1607, number(4) == 0x0002_0000, let parts = number(24, 2), parts <= 16 else { return nil }
        var marks: [Mark] = []
        for part in 0..<parts {
            guard let kind = number(26 + part * 12), let at = number(30 + part * 12), let count = number(34 + part * 12) else { return nil }
            switch kind {
            case 2 where count > 0:
                guard let value = piece(at, count) else { return nil }
                marks.append((fork, value))
            case 9 where count >= 32:
                guard let info = piece(at, 32) else { return nil }
                if info.contains(where: { $0 != 0 }) { marks.append((icon, info)) }
                guard count >= 70, let head = piece(at + 34, 4), head == Array("ATTR".utf8), let all = number(at + 68, 2) else { break }
                var next = at + 70
                for _ in 0..<all {
                    guard let place = number(next), let size = number(next + 4), let length = number(next + 10, 1), length > 1, let name = piece(next + 11, length - 1), let value = piece(place, size) else { return nil }
                    marks.append((String(decoding: name, as: UTF8.self), value))
                    next += (11 + length + 3) & ~3
                }
            default: break
            }
        }
        return marks
    }
}
