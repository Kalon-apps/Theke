import Darwin
import FileWorker
import Foundation

/// In place of macOS's password window: it asks nobody and gives no rights. The helper and everything around it are the real ones.
public final class StandInWindow: AdministratorWindow, @unchecked Sendable {
    /// What the user would read, one for each time.
    public private(set) var asked: [String] = []
    public private(set) var arguments: [String] = []
    public var isAgreed = true
    /// Done while the window is open.
    public var meanwhile: () -> Void = {}
    public var helper: Data?
    public init() {
        helper = FileManager.default.contents(atPath: StandInWindow.products + "/AdminHelper")
        precondition(helper != nil, "no helper was built")
    }
    /// Where the tests and what they start were built.
    static let products: String = {
        #if DEBUG
        let folder = "debug"
        #else
        let folder = "release"
        #endif
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path + "/.build/" + folder
    }()

    public func start(_ program: String, _ arguments: [String], purpose: String) throws -> Int32 {
        asked.append(purpose)
        self.arguments = arguments
        meanwhile()
        // Once, and what it holds is let go.
        meanwhile = {}
        guard isAgreed else { throw Trouble.stopped }
        var ends: [Int32] = [0, 0], actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?, child: pid_t = 0
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &ends) == 0 else { throw Trouble(errno) }
        posix_spawn_file_actions_init(&actions)
        posix_spawn_file_actions_adddup2(&actions, ends[1], 0)
        posix_spawn_file_actions_adddup2(&actions, ends[1], 1)
        posix_spawnattr_init(&attributes)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes); close(ends[1]) }
        var words: [UnsafeMutablePointer<CChar>?] = ([program] + arguments).map { strdup($0) } + [nil]
        defer { words.forEach { free($0) } }
        let result = posix_spawn(&child, program, &actions, &attributes, &words, nil)
        guard result == 0 else { close(ends[0]); throw Trouble(result) }
        return ends[0]
    }
}
