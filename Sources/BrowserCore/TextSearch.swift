import Darwin
import Dispatch

/// Looks for words inside files. Capitals don't count for the letters a to z. It only reads, and only plain files that are on the disk.
struct TextSearch: Sendable {
    /// Larger files are left out: they are films and disks, not texts.
    static let most: Int64 = 64 << 20
    private static let piece = 256 << 10
    private let word: [UInt8]

    init(_ word: String) { self.word = word.utf8.map(TextSearch.small) }

    private static func small(_ b: UInt8) -> UInt8 { b >= 65 && b <= 90 ? b + 32 : b }

    static func mayBeText(_ entry: Entry) -> Bool {
        entry.isReadableFile && !entry.flags.contains(.link) && entry.size > 0 && entry.size <= most
    }

    /// Whether the file in the open folder has it. What is no text ends at its first piece.
    func isIn(_ name: UnsafePointer<CChar>, _ folder: Int32, goOn: () -> Bool) -> Bool {
        let file = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return false }
        defer { close(file) }
        var s = stat()
        guard fstat(file, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_flags & UInt32(SF_DATALESS) == 0 else { return false }
        // The end of a piece is kept, for a word that lies across two.
        let keep = word.count - 1
        return withUnsafeTemporaryAllocation(byteCount: keep + TextSearch.piece, alignment: 16) { room in
            let base = room.baseAddress!.assumingMemoryBound(to: UInt8.self)
            var kept = 0, isFirst = true
            while goOn() {
                let count = Darwin.read(file, base + kept, TextSearch.piece)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                if isFirst, memchr(base, 0, min(count, 8192)) != nil { return false }
                isFirst = false
                for i in kept..<kept + count { base[i] = TextSearch.small(base[i]) }
                if memmem(base, kept + count, word, word.count) != nil { return true }
                let all = kept + count
                kept = min(keep, all)
                memmove(base, base + all - kept, kept)
            }
            return false
        }
    }

    /// Those of the items that have it, looked at by four at once.
    func filter(_ items: [Int], _ listing: Listing, _ folder: Int32, goOn: @Sendable () -> Bool) -> [Int] {
        let at = 4
        var has = [Bool](repeating: false, count: items.count)
        has.withUnsafeMutableBufferPointer { has in
            nonisolated(unsafe) let has = has
            DispatchQueue.concurrentPerform(iterations: min(at, items.count)) { first in
                for i in stride(from: first, to: items.count, by: at) where goOn() { has[i] = isIn(listing.name(items[i]), folder, goOn: goOn) }
            }
        }
        return items.indices.filter { has[$0] }.map { items[$0] }
    }
}
