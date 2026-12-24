import Darwin
import Foundation

/// A coloured word on a file, as the Finder writes it.
public struct Tag: Hashable, Sendable {
    /// The numbers are the ones of macOS.
    public enum Color: Int, CaseIterable, Sendable {
        case none, gray, green, purple, blue, yellow, red, orange
        /// As the Finder lists them.
        public static let inOrder: [Color] = [.red, .orange, .yellow, .green, .blue, .purple, .gray]
        public var name: String { self == .none ? "No colour" : rawName.prefix(1).uppercased() + rawName.dropFirst() }
        private var rawName: String { String(describing: self) }
    }
    public let name: String
    public let color: Color
    public init(_ name: String, _ color: Color = .none) { (self.name, self.color) = (name, color) }
    public static let usual = Color.inOrder.map { Tag($0.name, $0) }
}
