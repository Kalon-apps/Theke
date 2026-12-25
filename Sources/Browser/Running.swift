import BrowserCore
import Foundation

/// Starts a program of the user's own command and tells how it ended.
enum Running {
    /// The end of what the program says about itself.
    private final class Tail: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func add(_ more: Data) { lock.withLock { data = Data((data + more).suffix(2000)) } }
        var lastLine: String? { lock.withLock { String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).last.map(String.init) } }
    }

    /// `done` gets nil if all went well, else why not.
    static func start(_ program: String, _ arguments: [String], in folder: String, done: @escaping @MainActor @Sendable (String?) -> Void) {
        let process = Process(), pipe = Pipe(), tail = Tail()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: folder)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let more = handle.availableData
            if more.isEmpty { handle.readabilityHandler = nil } else { tail.add(more) }
        }
        process.terminationHandler = { process in
            let status = process.terminationStatus, wasStopped = process.terminationReason == .uncaughtSignal
            // What it said last may still be on its way.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                MainActor.assumeIsolated { done(status == 0 ? nil : tail.lastLine ?? (wasStopped ? "it was stopped" : "it failed with error \(status)")) }
            }
        }
        do { try process.run() } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async { MainActor.assumeIsolated { done("\(program) can't be started") } }
        }
    }
}

extension BrowserController {
    func run(_ command: OwnCommand) {
        guard pane.archive == nil else { return sayTakeOut() }
        guard !holdsHidden() else { return }
        let folder = pane.folder, name = command.name
        do {
            let arguments = try command.arguments(files: pane.chosenPaths, folder: folder)
            say("“\(name)” is running")
            app.outside.run(command.program, arguments, in: folder) { [weak self] trouble in
                guard let self else { return }
                say(trouble.map { "“\(name)” failed: \($0)" } ?? "“\(name)” is done")
                pane.refresh()
                pane.beside?.refresh()
            }
        } catch { say("“\(name)”: \(error.why)") }
    }
}
