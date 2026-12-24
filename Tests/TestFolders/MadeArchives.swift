import Foundation

/// Archives put together byte by byte, so that they can say things that no program would write.
public struct MadeZip {
    public struct File {
        public var name: [UInt8], content: [UInt8], mode: UInt16
        /// What the archive says instead of the truth.
        public var size: UInt32?, sum: UInt32?, isUTF8 = true, isWindows = false
        public var date: UInt32 = 0x5a21_6000
        public init(name: [UInt8], content: [UInt8] = [], mode: UInt16 = 0o100644, isUTF8: Bool = true, isWindows: Bool = false) { (self.name, self.content, self.mode, self.isUTF8, self.isWindows) = (name, content, mode, isUTF8, isWindows) }
    }
    public var files: [File] = []
    public init() {}

    public mutating func add(_ name: String, _ content: String = "", mode: UInt16 = 0o100644) { files.append(File(name: Array(name.utf8), content: Array(content.utf8), mode: mode)) }
    public mutating func add(_ file: File) { files.append(file) }

    public static func sum(_ bytes: [UInt8]) -> UInt32 {
        ~bytes.reduce(~0 as UInt32) { sum, byte in (0..<8).reduce(sum ^ UInt32(byte)) { s, _ in s & 1 == 1 ? s >> 1 ^ 0xedb8_8320 : s >> 1 } }
    }
    public var bytes: Data {
        var out = Data(), list = Data()
        func add<T: FixedWidthInteger>(_ n: T, to data: inout Data) { withUnsafeBytes(of: n.littleEndian) { data.append(contentsOf: $0) } }
        for f in files {
            let start = UInt32(out.count), flags: UInt16 = f.isUTF8 ? 0x800 : 0, sum = f.sum ?? MadeZip.sum(f.content), size = f.size ?? UInt32(f.content.count)
            add(0x0403_4b50 as UInt32, to: &out); add(20 as UInt16, to: &out); add(flags, to: &out); add(0 as UInt16, to: &out); add(f.date, to: &out); add(sum, to: &out)
            add(UInt32(f.content.count), to: &out); add(size, to: &out); add(UInt16(f.name.count), to: &out); add(0 as UInt16, to: &out)
            out.append(contentsOf: f.name); out.append(contentsOf: f.content)
            add(0x0201_4b50 as UInt32, to: &list); add((f.isWindows ? 20 : 3 << 8 | 20) as UInt16, to: &list); add(20 as UInt16, to: &list); add(flags, to: &list); add(0 as UInt16, to: &list); add(f.date, to: &list); add(sum, to: &list)
            add(UInt32(f.content.count), to: &list); add(size, to: &list); add(UInt16(f.name.count), to: &list)
            for _ in 0..<4 { add(0 as UInt16, to: &list) }
            add(f.isWindows ? 0 : UInt32(f.mode) << 16, to: &list); add(start, to: &list)
            list.append(contentsOf: f.name)
        }
        let start = UInt32(out.count)
        out.append(list)
        add(0x0605_4b50 as UInt32, to: &out); add(0 as UInt32, to: &out); add(UInt16(files.count), to: &out); add(UInt16(files.count), to: &out); add(UInt32(list.count), to: &out); add(start, to: &out); add(0 as UInt16, to: &out)
        return out
    }
}

public struct MadeTar {
    public private(set) var bytes = Data()
    /// Without the empty blocks at the end.
    public var isCut = false
    public init() {}

    /// `kind`: "0" file, "1" another name of a file, "2" link, "3" and "4" devices, "5" folder, "6" pipe.
    public mutating func add(_ name: String, _ content: String = "", kind: Character = "0", link: String = "", mode: Int = 0o644, size: Int? = nil, time: Int = 1_700_000_000) { add(name, Array(content.utf8), kind: kind, link: link, mode: mode, size: size, time: time) }
    public mutating func add(_ name: String, _ content: [UInt8], kind: Character = "0", link: String = "", mode: Int = 0o644, size: Int? = nil, time: Int = 1_700_000_000) {
        // A name that doesn't fit into the head stands in a block before it.
        if name.utf8.count > 100 { add("././@LongLink", name + "\0", kind: "L") }
        if link.utf8.count > 100 { add("././@LongLink", link + "\0", kind: "K") }
        var head = [UInt8](repeating: 0, count: 512)
        func put(_ text: String, _ at: Int, _ most: Int) { for (i, b) in text.utf8.prefix(most).enumerated() { head[at + i] = b } }
        func octal(_ n: Int, _ width: Int) -> String { let s = String(n, radix: 8); return String(repeating: "0", count: max(0, width - s.count)) + s }
        put(name, 0, 100); put(octal(mode, 7), 100, 7); put(octal(501, 7), 108, 7); put(octal(20, 7), 116, 7)
        put(octal(size ?? content.count, 11), 124, 11); put(octal(time, 11), 136, 11); put("        ", 148, 8)
        head[156] = kind.asciiValue!
        put(link, 157, 100); put("ustar  ", 257, 7)
        put(octal(head.reduce(0) { $0 + Int($1) }, 6) + "\0 ", 148, 8)
        bytes.append(contentsOf: head)
        bytes.append(contentsOf: content)
        bytes.append(Data(count: (512 - content.count % 512) % 512))
    }
    public var whole: Data { isCut ? bytes : bytes + Data(count: 1024) }
}

extension TestFolder {
    @discardableResult public func data(_ name: String, _ bytes: Data) -> String {
        let path = file(name)
        try! bytes.write(to: URL(fileURLWithPath: path))
        return path
    }
}
/// Another program of macOS that knows archives, to see whether both understand each other.
@discardableResult public func runTool(_ path: String, _ arguments: [String], in folder: String) -> String {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = arguments
    p.currentDirectoryURL = URL(fileURLWithPath: folder)
    p.standardOutput = pipe
    p.standardError = pipe
    try! p.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}
