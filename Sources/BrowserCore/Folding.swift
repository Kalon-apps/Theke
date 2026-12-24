import Foundation

/// Compares names as people do: capitals and accents don't count.
enum Folding {
    /// Plain letters are changed byte by byte; only other names go the slow way.
    static func fold(_ name: Slice<UnsafeBufferPointer<UInt8>>, _ use: (UnsafeBufferPointer<UInt8>) -> Void, scratch: inout [UInt8]) {
        scratch.removeAll(keepingCapacity: true)
        var plain = true
        for b in name {
            if b >= 128 { plain = false; break }
            scratch.append(b >= 65 && b <= 90 ? b + 32 : b)
        }
        if !plain { scratch = Array(fold(String(decoding: name, as: UTF8.self)).utf8) }
        scratch.withUnsafeBufferPointer(use)
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).lowercased()
    }
}
