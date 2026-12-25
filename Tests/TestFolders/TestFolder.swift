import Darwin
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
        do { try FileManager.default.removeItem(atPath: path) } catch {
            loosen()
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    /// Takes off whatever keeps something in the folder from being removed. Follows no link and stays on this disk.
    private func loosen() { loosenAll("") }
    /// The same for a part of it.
    public func loosenAll(_ name: String) {
        var ways: [UnsafeMutablePointer<CChar>?] = [strdup(name.isEmpty ? path : inside(name)), nil]
        defer { free(ways[0]) }
        guard let all = fts_open(&ways, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return }
        defer { fts_close(all) }
        while let one = fts_read(all) {
            guard one.pointee.fts_info != UInt16(FTS_DP), let place = one.pointee.fts_path else { continue }
            lchflags(place, 0)
            guard one.pointee.fts_info != UInt16(FTS_SL), one.pointee.fts_info != UInt16(FTS_SLNONE) else { continue }
            Self.setAccess(String(cString: place), "")
            if one.pointee.fts_info != UInt16(FTS_F) { chmod(place, 0o700) }
        }
    }
    private static func setAccess(_ path: String, _ entries: String) {
        guard let list = entries.isEmpty ? acl_init(1) : acl_from_text("!#acl 1\n" + entries) else { return }
        acl_set_link_np(path, ACL_TYPE_EXTENDED, list)
        acl_free(UnsafeMutableRawPointer(list))
    }
    /// Somebody else may read it: an entry that has nothing to do with deleting.
    public static let friend = "group:ABCDEFAB-CDEF-ABCD-EFAB-CDEF00000014:staff:20:allow:read,readattr\n"
    static let everyone = "group:ABCDEFAB-CDEF-ABCD-EFAB-CDEF0000000C:everyone:12:"
    /// As macOS does it with the folders of Home.
    public func protect(_ name: String, also entries: String = "") { Self.setAccess(inside(name), Self.everyone + "deny:delete\n" + entries) }
    /// Nothing may be deleted from this folder.
    public func forbidTaking(_ name: String) { Self.setAccess(inside(name), Self.everyone + "deny:delete_child\n") }
    public func lock(_ name: String, _ on: Bool = true) { precondition(lchflags(inside(name), on ? UInt32(UF_IMMUTABLE) : 0) == 0) }
    /// Access list, lock and mode, for comparing.
    public func hold(_ name: String) -> String {
        var s = stat()
        guard lstat(inside(name), &s) == 0 else { return "not there" }
        var text = "\(s.st_flags & UInt32(UF_IMMUTABLE) != 0 ? "locked " : "")\(String(s.st_mode & 0o777, radix: 8))"
        if let list = acl_get_link_np(inside(name), ACL_TYPE_EXTENDED) {
            if let t = acl_to_text(list, nil) { text += " " + String(cString: t).split(separator: "\n").dropFirst().map { $0.split(separator: ":", maxSplits: 2).last! }.joined(separator: " + "); acl_free(t) }
            acl_free(UnsafeMutableRawPointer(list))
        }
        return text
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
