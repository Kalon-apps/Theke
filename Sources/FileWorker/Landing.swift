import Foundation

/// A new, empty folder of the program's own, where another program puts files that it has only promised. From there they are copied to where they were dropped.
public struct Landing: Sendable {
    private let place: String, name: String
    public var folder: String { Worker.join(place, name) }
    /// Can touch nothing else.
    private var hand: Hand { let name = name; return Hand { $0.contains("/" + name) } }
    /// Below the folder for passing files that macOS gives each user.
    public init?(in place: String) {
        self.place = place.count > 1 && place.hasSuffix("/") ? String(place.dropLast()) : place
        name = "theke-" + UUID().uuidString
        do { try hand.makeFolder(name, in: Folder(self.place), mode: 0o700) } catch { return nil }
    }
    /// How many bytes have come so far.
    public var size: Int {
        let all = FileManager.default.enumerator(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: [.fileSizeKey])
        return (all?.compactMap { try? ($0 as? URL)?.resourceValues(forKeys: [.fileSizeKey]).fileSize } ?? []).reduce(0, +)
    }
    /// With what is in it. It is always the folder that was made here.
    public func takeAway() { if let parent = try? Folder(place) { try? hand.remove(name, in: parent, force: true) } }
}
