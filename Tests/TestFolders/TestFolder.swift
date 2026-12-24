import Foundation

/// A new folder for one test, taken away at its end. All of them lie below $BROWSER_TEST_ROOT, which
/// the program itself then never leaves (see Fence.swift); every path that leads out of the folder stops the tests.
public final class TestFolder {
    public let path: String

    public init() {
        Silence.check()
        guard let root = ProcessInfo.processInfo.environment["BROWSER_TEST_ROOT"] else { fatalError("Run the tests with `make test`; it names the folder they may not leave") }
        let made = URL(fileURLWithPath: root).appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        path = String(cString: realpath(made.path, nil)!)
    }

    deinit {
        chmod(path, 0o755)
        try? FileManager.default.removeItem(atPath: path)
    }

    private func inside(_ name: String) -> String {
        precondition(!name.hasPrefix("/") && !name.split(separator: "/").contains(".."), "a test may not leave its folder")
        return path + "/" + name
    }

    @discardableResult public func folder(_ name: String) -> String {
        try! FileManager.default.createDirectory(atPath: inside(name), withIntermediateDirectories: true)
        return inside(name)
    }

    @discardableResult public func file(_ name: String, _ text: String = "", changed: Int? = nil) -> String {
        let target = inside(name)
        try! FileManager.default.createDirectory(atPath: (target as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! Data(text.utf8).write(to: URL(fileURLWithPath: target))
        if let changed { try! FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(changed))], ofItemAtPath: target) }
        return target
    }

    public func link(_ name: String, to target: String) { precondition(symlink(target, inside(name)) == 0) }
    public func pipe(_ name: String) { precondition(mkfifo(inside(name), 0o644) == 0) }
    public func hide(_ name: String) { precondition(chflags(inside(name), UInt32(UF_HIDDEN)) == 0) }
    public func mode(_ name: String, _ mode: mode_t) { precondition(chmod(inside(name), mode) == 0) }
    public func remove(_ name: String) { try! FileManager.default.removeItem(atPath: inside(name)) }
    public func text(_ name: String) -> String? { try? String(contentsOfFile: inside(name), encoding: .utf8) }
}
