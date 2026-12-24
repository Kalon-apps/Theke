import Darwin
import Foundation

/// Keeps tests and trials away from real files. Every way to a disk goes through here first. With $BROWSER_TEST_ROOT set,
/// a path that leads out of that folder, also through a link, ends the program before anything is read. Usually it does nothing.
public enum Fence {
    public static let root: String? = ProcessInfo.processInfo.environment["BROWSER_TEST_ROOT"].flatMap { $0.isEmpty ? nil : real($0) ?? Paths.clean($0) }
    /// Tests put a disk here that takes its time.
    nonisolated(unsafe) static var slowDisk: (@Sendable (String) -> Void)?

    public static func check(_ path: String) {
        slowDisk?(path)
        guard let root, !holds(path, root) else { return }
        fatalError("A test wanted to leave its folder: \(path)")
    }
    /// The disks a test may know: the one of the Mac, and those it made.
    static func allows(disk path: String) -> Bool { root.map { path == "/" || holds(path, $0) } ?? true }

    static func holds(_ path: String, _ root: String) -> Bool {
        // What isn't there leads nowhere, but the nearest folder above it may.
        var here = Paths.clean(path)
        while true {
            if let real = real(here) { return Paths.isInside(real, root) }
            guard let up = Paths.parent(here) else { return false }
            here = up
        }
    }
    private static func real(_ path: String) -> String? {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }
}
