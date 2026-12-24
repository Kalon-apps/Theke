import Darwin
import Foundation

/// A coloured word on a file, as the Finder writes it.
public struct Tag: Hashable, Sendable {
    /// The numbers are the ones of macOS.
    public enum Color: Int, CaseIterable, Sendable {
        case none, gray, green, purple, blue, yellow, red, orange
        /// As the Finder lists them.
        public static let inOrder: [Color] = [.red, .orange, .yellow, .green, .blue, .purple, .gray]
        public var name: String { self == .none ? "No colour" : String(describing: self).prefix(1).uppercased() + String(describing: self).dropFirst() }
    }
    public let name: String
    public let color: Color
    public init(_ name: String, _ color: Color = .none) { (self.name, self.color) = (name, color) }
    public static let usual = Color.inOrder.map { Tag($0.name, $0) }

    /// The name, a new line and the number of the colour. Older ones have only the name.
    public init(written: String) {
        let parts = written.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        self.init(String(parts[0]), parts.count > 1 ? Int(parts[1]).flatMap(Color.init) ?? .none : .none)
    }
    public var written: String { "\(name)\n\(color.rawValue)" }

    /// Asks the disk, so never on the main thread. Of a link it is its own tags.
    public static func of(_ path: String) -> [Tag] {
        Fence.check(path)
        guard let data = note("com.apple.metadata:_kMDItemUserTags", at: path) else { return [] }
        return ((try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String] ?? []).map(Tag.init(written:))
    }
    /// What is noted beside the content of a file.
    static func note(_ name: String, at path: String) -> Data? {
        withUnsafeTemporaryAllocation(byteCount: 4096, alignment: 8) { buffer in
            let size = getxattr(path, name, buffer.baseAddress, buffer.count, 0, XATTR_NOFOLLOW)
            return size > 0 ? Data(bytes: buffer.baseAddress!, count: size) : nil
        }
    }
}
