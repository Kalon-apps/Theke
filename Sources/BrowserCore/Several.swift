import Darwin
import Foundation

/// The same work for many things, done by a few at once.
enum Several {
    /// More help little, because the disk's own part of macOS lets only a few in, and the rest of the Mac wants to work too.
    static let most = 4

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
