import BrowserCore
import Foundation

/// Tells work in the background to stop.
final class StopSign: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false
    var isUp: Bool { lock.lock(); defer { lock.unlock() }; return on }
    func raise() { lock.lock(); on = true; lock.unlock() }
}

/// Reads and orders a folder away from the main thread.
enum Reading {
    typealias Result = Swift.Result<(listing: Listing, order: [Int32]), ReadError>

    static func read(_ path: String, _ sort: Sort, goOn: () -> Bool = { true }) -> Result {
        do {
            let listing: Listing
            do { listing = try FolderReader.read(path) { _ in goOn() } } catch ReadError.notAFolder { listing = try Inside.read(path, goOn: goOn) }
            return .success((listing, sort.order(listing)))
        } catch { return .failure(error as? ReadError ?? .other(0)) }
    }

    /// `done` runs on the main thread, and not at all once the sign is raised.
    @MainActor @discardableResult
    static func start(_ path: String, _ sort: Sort, done: @escaping @MainActor (Result) -> Void) -> StopSign {
        let stop = StopSign()
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            let result = read(path, sort) { !stop.isUp }
            DispatchQueue.main.async {
                Work.end()
                if !stop.isUp { done(result) }
            }
        }
        return stop
    }
}

/// Counts what is still under way, so that a picture for checking the design is taken when all is done.
@MainActor enum Work {
    private(set) static var open = 0
    nonisolated static func begin() { MainActor.assumeIsolated { open += 1 } }
    nonisolated static func end() { MainActor.assumeIsolated { open -= 1 } }

    /// Lets everything under way come to its end.
    static func settle(_ limit: Double = 10) {
        let end = Date(timeIntervalSinceNow: limit)
        var calm = 0
        while Date() < end, calm < 4 {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
            calm = open == 0 ? calm + 1 : 0
        }
    }
}
