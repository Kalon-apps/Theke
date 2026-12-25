import BrowserCore
import Darwin
import FileWorker
import Foundation
import MachO
import Security

/// macOS's own window for the administrator's password or fingerprint. This program learns only yes or no.
struct PasswordWindow: AdministratorWindow {
    /// scripts/bundle.sh puts the helper into this program as data, so that no file beside it can be changed unseen. A plain build has none.
    let helper: Data? = {
        var size = 0
        guard let header = _dyld_get_image_header(0), let start = getsectiondata(UnsafeRawPointer(header).assumingMemoryBound(to: mach_header_64.self), "__TEXT", "__admin", &size), size > 0 else { return nil }
        return Data(bytesNoCopy: start, count: size, deallocator: .none)
    }()

    private typealias Start = @convention(c) (AuthorizationRef, UnsafePointer<CChar>, UInt32, UnsafePointer<UnsafeMutablePointer<CChar>?>, UnsafeMutablePointer<UnsafeMutablePointer<FILE>?>?) -> OSStatus

    func start(_ program: String, _ arguments: [String], purpose: String) throws -> Int32 {
        // No test ever opens it.
        precondition(ProcessInfo.processInfo.environment["BROWSER_TEST_ROOT"] == nil)
        // Old, and without a word in Swift, but the only way that leaves nothing behind. If macOS drops it one day, it is as without a helper.
        guard let call = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "AuthorizationExecuteWithPrivileges") else { throw Trouble.notYours }
        var rights: AuthorizationRef?
        guard AuthorizationCreate(nil, nil, [], &rights) == errAuthorizationSuccess, let rights else { throw Trouble.guarded }
        // Given back as soon as the helper runs. The next change asks again.
        defer { AuthorizationFree(rights, .destroyRights) }
        let answer = kAuthorizationRightExecute.withCString { right in
            "\(Product.name) wants to \(purpose).".withCString { text in
                kAuthorizationEnvironmentPrompt.withCString { prompt in
                    var item = AuthorizationItem(name: right, valueLength: 0, value: nil, flags: 0)
                    var words = AuthorizationItem(name: prompt, valueLength: strlen(text), value: UnsafeMutableRawPointer(mutating: text), flags: 0)
                    return withUnsafeMutablePointer(to: &item) { item in
                        withUnsafeMutablePointer(to: &words) { words in
                            var wanted = AuthorizationRights(count: 1, items: item), around = AuthorizationEnvironment(count: 1, items: words)
                            return AuthorizationCopyRights(rights, &wanted, &around, [.interactionAllowed, .extendRights], nil)
                        }
                    }
                }
            }
        }
        // Wrong passwords end here as well: macOS has said so already.
        if answer == errAuthorizationCanceled || answer == errAuthorizationDenied { throw Trouble.stopped }
        guard answer == errAuthorizationSuccess else { throw Trouble.guarded }
        var words: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil], stream: UnsafeMutablePointer<FILE>?
        defer { words.forEach { free($0) } }
        guard unsafeBitCast(call, to: Start.self)(rights, program, 0, &words, &stream) == errAuthorizationSuccess, let stream else { throw Trouble.guarded }
        defer { fclose(stream) }
        let pipe = fcntl(fileno(stream), F_DUPFD_CLOEXEC, 3)
        guard pipe >= 0 else { throw Trouble.guarded }
        return pipe
    }
}
