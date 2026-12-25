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
    /// With `owners`, macOS minds whose the items on it are, as on the disk it starts from.
    public init(image: String, at path: String, owners: Bool = false) {
        self.path = path
        let said = SmallDisk.hdiutil(["attach", "-nobrowse", "-noverify", "-noautoopen", "-noautofsck"] + (owners ? ["-owners", "on"] : []) + ["-mountpoint", path, image])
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

    @discardableResult static func hdiutil(_ arguments: [String]) -> String {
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

extension SmallDisk {
    /// A disk with folders that belong to the administrator, as macOS itself sees it. Nobody needs any rights for that: the owner is written
    /// into the image, while it is not in use. `make` gets the path of the disk; `foreign` are the names of folders, each only once on it.
    public static func withForeign(_ folder: TestFolder, _ foreign: [String], make: (String) -> Void) -> SmallDisk {
        let image = folder.path + "/foreign.dmg", place = folder.folder("disk")
        hdiutil(["create", "-size", "12m", "-fs", "HFS+", "-volname", "test", "-layout", "NONE", "-quiet", image])
        let first = SmallDisk(image: image, at: place, owners: true)
        make(place)
        sync()
        first.takeAway()
        var bytes = [UInt8](FileManager.default.contents(atPath: image)!)
        func number(_ n: UInt32) -> [UInt8] { withUnsafeBytes(of: n.bigEndian) { Array($0) } }
        for name in foreign {
            // The record of a folder: its name, two bytes for the kind, and after 32 bytes owner and group.
            let key = name.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 255)] }, own = number(getuid())
            var changed = 0
            for i in 0..<(bytes.count - 64) where bytes[i] == key[0] && bytes[i + 1] == key[1] && bytes[i..<(i + key.count)].elementsEqual(key) {
                let record = i + key.count
                guard bytes[record] == 0, bytes[record + 1] == 1, bytes[(record + 32)..<(record + 36)].elementsEqual(own) else { continue }
                bytes.replaceSubrange((record + 32)..<(record + 40), with: number(0) + number(80))
                changed += 1
            }
            precondition(changed > 0, "\(name) was not found on the disk")
        }
        try! Data(bytes).write(to: URL(fileURLWithPath: image))
        return SmallDisk(image: image, at: place, owners: true)
    }
}
