import Darwin
import Foundation

/// A small made-up disk in the test's folder. It is not shown anywhere and is taken away at the end.
public final class SmallDisk: @unchecked Sendable {
    public let path: String
    private var device = ""
    /// Set for a disk that several tests use one after the other: called instead of taking it away.
    public var whenDone: (() -> Void)?
    public static let areWanted = ProcessInfo.processInfo.environment["BROWSER_TEST_DISKS"] != nil

    /// It stands in the folder as "disk".
    public convenience init(_ folder: TestFolder, _ system: String, megabytes: Int = 40) {
        let image = folder.path + "/disk.dmg"
        _ = SmallDisk.hdiutil(["create", "-size", "\(megabytes)m", "-fs", system, "-volname", "test", "-quiet", image])
        self.init(image: image, at: folder.folder("disk"))
        mkdir(path + "/trash", 0o755)
    }
    /// For tests of windows, which share the main thread: made away from it, since macOS can take seconds.
    @concurrent public static func made(in folder: TestFolder, _ system: String) async -> SmallDisk { SmallDisk(folder, system) }
    public init(image: String, at path: String) {
        self.path = path
        let said = SmallDisk.hdiutil(["attach", "-nobrowse", "-noverify", "-noautoopen", "-noautofsck", "-mountpoint", path, image])
        device = said.split(separator: "\n").first?.split(separator: " ").first.map(String.init) ?? ""
        precondition(device.hasPrefix("/dev/disk"), "no disk: \(said)")
    }
    public func takeAway(force: Bool = false) {
        if let whenDone { return whenDone() }
        guard !device.isEmpty else { return }
        for _ in 0..<5 { if SmallDisk.hdiutil(["detach", device] + (force ? ["-force"] : [])).contains("ejected") { break }; usleep(200_000) }
        device = ""
    }
    deinit { takeAway(force: true) }

    @discardableResult private static func hdiutil(_ arguments: [String]) -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        p.arguments = arguments
        p.standardOutput = pipe
        p.standardError = pipe
        try! p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
