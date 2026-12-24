import Darwin
import Foundation

/// The same work for many things, done by a few at once.
enum Several {
    /// Measured with a million items: four need 3.3 s, six 2.5 s, twelve 2.2 s but twice the work of the processor.
    static let most = 6

    /// Each number below `count` once, in the order in which somebody has time. `goOn` is asked before each. Everybody has working memory of their own.
    static func each(_ count: Int, _ goOn: @Sendable () -> Bool, _ work: @Sendable (Int, UnsafeMutableRawBufferPointer) -> Void) {
        let lock = NSLock()
        nonisolated(unsafe) var next = 0
        DispatchQueue.concurrentPerform(iterations: min(most, count)) { _ in
            let room = UnsafeMutableRawBufferPointer.allocate(byteCount: FolderReader.roomNeeded, alignment: 16)
            defer { room.deallocate() }
            while goOn() {
                lock.lock(); let mine = next; next += 1; lock.unlock()
                guard mine < count else { return }
                work(mine, room)
            }
        }
    }
}
