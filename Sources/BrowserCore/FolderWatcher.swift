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

    /// The stream is made in the background, since finding the real path can take as long as the disk likes.
    private final class Stream: @unchecked Sendable {
        private let lock = NSLock()
        private var stream: FSEventStreamRef?
        private var isEnded = false
        func begin(_ new: FSEventStreamRef) {
            lock.lock(); defer { lock.unlock() }
            guard !isEnded else { FSEventStreamInvalidate(new); FSEventStreamRelease(new); return }
            if FSEventStreamStart(new) { stream = new } else { FSEventStreamInvalidate(new); FSEventStreamRelease(new) }
        }
        func end() {
            lock.lock(); defer { lock.unlock() }
            isEnded = true
            guard let stream else { return }
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }

    private let stream = Stream()
    private static let queue = DispatchQueue(label: "folders.watch", qos: .utility)

    public init(_ folders: [String], latency: TimeInterval = 0.15, onChange: @escaping () -> Void) {
        // What happens from now on counts, also while the stream is still being made.
        let since = FSEventsGetCurrentEventId(), stream = stream
        nonisolated(unsafe) let onChange = onChange
        DispatchQueue.global(qos: .userInitiated).async {
            if let new = FolderWatcher.make(folders, since, latency, onChange) { stream.begin(new) }
        }
    }

    deinit {
        // Ending waits for a stream that is just being started, so not on the main thread.
        let stream = stream
        DispatchQueue.global(qos: .utility).async { stream.end() }
    }

    private static func make(_ folders: [String], _ since: FSEventStreamEventId, _ latency: TimeInterval, _ onChange: @escaping () -> Void) -> FSEventStreamRef? {
        // macOS reports the real path, without links.
        let real = folders.compactMap(AskDisk.realPath)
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
        guard let stream = FSEventStreamCreate(nil, callback, &context, real as CFArray, since, latency, how) else { return nil }
        FSEventStreamSetDispatchQueue(stream, queue)
        return stream
    }
}
