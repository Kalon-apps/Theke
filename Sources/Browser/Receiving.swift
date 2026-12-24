import AppKit
import BrowserCore
import FileWorker

/// Dropped things that are not files yet: an attachment out of Mail, a photo out of Photos, a picture out of a browser, a piece of text.
extension BrowserController {
    /// Everything a view may be told of when it is dragged over it.
    static let taken: [NSPasteboard.PasteboardType] = [.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) } + [.png, .tiff, .string]

    /// What would happen if it were let go over this folder.
    func offer(_ info: NSDraggingInfo, on folder: String?) -> NSDragOperation {
        let paths = app.outside.files(on: info.draggingPasteboard)
        guard paths.isEmpty else { return drop(paths, on: folder, info.draggingSourceOperationMask) }
        guard look.settings.fileChanges, let folder, !isInArchive(folder), folder != app.surroundings.home + "/.Trash", info.draggingSourceOperationMask.contains(.copy),
              info.draggingPasteboard.availableType(from: Self.taken) != nil else { return [] }
        return .copy
    }
    func take(_ info: NSDraggingInfo, on folder: String) -> Bool {
        let board = info.draggingPasteboard, paths = app.outside.files(on: board)
        guard paths.isEmpty else { return dropped(paths, on: folder, info.draggingSourceOperationMask) }
        guard offer(info, on: folder) != [] else { return false }
        let promises = app.outside.promises(on: board)
        if promises.isEmpty {
            // A link that is dragged out of a browser is only its address.
            guard board.availableType(from: [.URL]) == nil || board.availableType(from: [.png, .tiff]) != nil, let clip = Clip(board) else { return false }
            spring.dropped()
            write(clip, in: folder)
            return true
        }
        guard let landing = Landing(in: app.outside.landingPlace) else { say("There is no place for passing files"); return false }
        spring.dropped()
        say(promises.count == 1 ? "Waiting for the file…" : "Waiting for \(promises.count) files…")
        Work.begin()
        app.outside.receive(promises, into: landing.folder) { [weak self] files, isWhole in
            Work.end()
            guard let self, !files.isEmpty else { landing.takeAway(); self?.say("The other program did not hand anything over"); return }
            start(.copy(files, to: folder), note: isWhole ? nil : "Not everything was handed over") { _ in landing.takeAway() }
        }
        return true
    }
}

/// Asks for promised files and counts what has arrived, on whatever thread.
final class Tray: @unchecked Sendable {
    @MainActor static func fill(_ promises: [NSFilePromiseReceiver], _ folder: String, _ done: @escaping @MainActor @Sendable ([String], Bool) -> Void) {
        let queue = OperationQueue(), tray = Tray()
        for promise in promises {
            // The names come from the other program; only what is in the folder counts.
            promise.receivePromisedFiles(atDestination: URL(fileURLWithPath: folder, isDirectory: true), options: [:], operationQueue: queue) { url, error in
                tray.put(error == nil && url.standardizedFileURL.deletingLastPathComponent().lastPathComponent == Paths.name(folder) ? url.standardizedFileURL.path : nil)
            }
            // Known only now; the reader is called once for each.
            tray.expect(max(1, promise.fileNames.count))
        }
        tray.whenFull { files, isWhole in DispatchQueue.main.async { MainActor.assumeIsolated { done(files, isWhole) } } }
    }

    private let lock = NSLock()
    private var files: [String] = [], arrived = 0, due = 0, done: (([String], Bool) -> Void)?
    func expect(_ count: Int) { lock.withLock { due += count } }
    func put(_ file: String?) { lock.withLock { arrived += 1; if let file { files.append(file) } }; look() }
    func whenFull(_ work: @escaping ([String], Bool) -> Void) { lock.withLock { done = work }; look() }
    private func look() {
        let ready = lock.withLock { () -> (([String], Bool) -> Void, [String])? in
            guard let done, arrived >= due else { return nil }
            self.done = nil
            return (done, files.sorted())
        }
        if let ready { ready.0(ready.1, ready.1.count == arrived) }
    }
}
