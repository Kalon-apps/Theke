// From Thyra (MIT, see NOTICE), shortened to what a file manager needs.
import CoreServices
import Foundation

/// Calls back on the main queue when something changes directly in one of the given folders.
/// macOS reports whole trees; what happens deeper down is dropped on a background queue.
public final class FolderWatcher {
    private final class Handler {
        let folders: Set<String>
        let onChange: () -> Void
        init(_ folders: Set<String>, _ onChange: @escaping () -> Void) { self.folders = folders; self.onChange = onChange }
    }

    private var stream: FSEventStreamRef?
    private static let queue = DispatchQueue(label: "folders.watch", qos: .utility)

    public init?(_ folders: [String], latency: TimeInterval = 0.15, onChange: @escaping () -> Void) {
        // macOS reports the real path, without links.
        let real = folders.compactMap(FolderWatcher.realPath)
        guard !real.isEmpty else { return nil }
        let handler = Handler(Set(real), onChange)
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(handler).toOpaque(), retain: { info in
            guard let info else { return nil }
            return UnsafeRawPointer(Unmanaged<Handler>.fromOpaque(info).retain().toOpaque())
        }, release: { info in
            guard let info else { return }
            Unmanaged<Handler>.fromOpaque(info).release()
        }, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let handler = Unmanaged<Handler>.fromOpaque(info).takeUnretainedValue()
            let paths = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            let always = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged)
            for i in 0..<count {
                var path = String(cString: paths[i])
                while path.count > 1, path.hasSuffix("/") { path.removeLast() }
                if flags[i] & always != 0 || handler.folders.contains(path) {
                    DispatchQueue.main.async(execute: handler.onChange)
                    return
                }
            }
        }
        let how = FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(nil, callback, &context, real as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, how)
        else { return nil }
        FSEventStreamSetDispatchQueue(stream, FolderWatcher.queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return nil
        }
        self.stream = stream
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    static func realPath(_ path: String) -> String? {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }
}
