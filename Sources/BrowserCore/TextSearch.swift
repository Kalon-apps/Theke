import Darwin
import Dispatch

/// Looks for words inside files. Capitals don't count. It only reads, and only plain files that are on the disk.
struct TextSearch: Sendable {
    /// Larger files are left out: they are films and disks, not texts.
    static let most: Int64 = 64 << 20
    private static let piece = 256 << 10
    /// The word with "ä" as one letter, and as two (a and its dots) where that differs. A text may hold either.
    private let words: [[UInt8]]

    init(_ word: String) {
        words = [word.precomposedStringWithCanonicalMapping, word.decomposedStringWithCanonicalMapping].reduce(into: []) { all, text in
            var bytes = Array(text.utf8)
            bytes.withUnsafeMutableBufferPointer { if let start = $0.baseAddress { TextSearch.makeSmall(start, 0, $0.count) } }
            if !all.contains(bytes) { all.append(bytes) }
        }
    }

    /// The small letter for each letter of two bytes (Ü, Σ, Ж), where that has two bytes as well.
    private static let pairs: [UInt16] = (0..<0x800).map { n in
        guard n >= 0x80, let letter = Unicode.Scalar(UInt32(n)), case let small = letter.properties.lowercaseMapping.unicodeScalars, small.count == 1, let one = small.first, (0x80..<0x800).contains(one.value) else { return UInt16(n) }
        return UInt16(one.value)
    }
    /// Turns capitals into small letters where they stand; the length stays.
    private static func makeSmall(_ text: UnsafeMutablePointer<UInt8>, _ from: Int, _ to: Int) {
        var i = from
        while i < to {
            let b = text[i]
            if b < 0x80 {
                if b >= 65, b <= 90 { text[i] = b + 32 }
            } else if b >= 0xC2, b < 0xE0, i + 1 < to, text[i + 1] & 0xC0 == 0x80 {
                let small = pairs[Int(b & 0x1F) << 6 | Int(text[i + 1] & 0x3F)]
                text[i] = 0xC0 | UInt8(small >> 6)
                i += 1
                text[i] = 0x80 | UInt8(small & 0x3F)
            }
            i += 1
        }
    }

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
        let keep = max(1, words.reduce(0) { max($0, $1.count) } - 1)
        return withUnsafeTemporaryAllocation(byteCount: keep + TextSearch.piece, alignment: 16) { room in
            let base = room.baseAddress!.assumingMemoryBound(to: UInt8.self)
            var kept = 0, isFirst = true
            while goOn() {
                let count = Darwin.read(file, base + kept, TextSearch.piece)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                if isFirst, memchr(base, 0, min(count, 8192)) != nil { return false }
                isFirst = false
                // The last letter may lie across the two pieces.
                TextSearch.makeSmall(base, max(0, kept - 1), kept + count)
                if words.contains(where: { memmem(base, kept + count, $0, $0.count) != nil }) { return true }
                let all = kept + count
                kept = min(keep, all)
                memmove(base, base + all - kept, kept)
            }
            return false
        }
    }

    /// Leaves in each listing only the files that have it. All files of all folders are shared out among several at once.
    func filter<One>(_ all: inout [One], listing: WritableKeyPath<One, Listing>, folder: KeyPath<One, Int32>, goOn: @escaping @Sendable () -> Bool) {
        let files = all.indices.flatMap { at in all[at][keyPath: listing].entries.indices.map { (at, $0) } }
        guard !files.isEmpty else { return }
        var has = [Bool](repeating: false, count: files.count)
        has.withUnsafeMutableBufferPointer { has in
            nonisolated(unsafe) let has = has, all = all
            Several.each(files.count, goOn) { i, _ in
                let one = all[files[i].0]
                has[i] = isIn(one[keyPath: listing].name(files[i].1), one[keyPath: folder], goOn: goOn)
            }
        }
        var fitting = [[Int]](repeating: [], count: all.count)
        for (i, file) in files.enumerated() where has[i] { fitting[file.0].append(file.1) }
        for at in all.indices { all[at][keyPath: listing] = all[at][keyPath: listing].only(fitting[at]) }
    }
}
