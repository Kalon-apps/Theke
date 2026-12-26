import Foundation

/// Decides which names a filter, a search or a pattern accepts.
public struct NameTest: Sendable {
    private enum Rule: Sendable { case words([[UInt8]]), pattern([UInt8]), start([UInt8]) }
    private let rule: Rule

    /// Every word must be in the name, in any order. Capitals and accents don't count.
    public init(words: String) {
        rule = .words(Folding.fold(words).split(separator: " ").map { Array($0.utf8) })
    }

    /// The same with the texts already taken apart; one may have spaces in it.
    public init(all words: [String]) { rule = .words(words.map { Array(Folding.fold($0).utf8) }.filter { !$0.isEmpty }) }

    /// "*" stands for anything, "?" for one character. The whole name must fit.
    public init(pattern: String) { rule = .pattern(Array(Folding.fold(pattern).utf8)) }

    /// The name begins with the text.
    public init(start: String) { rule = .start(Array(Folding.fold(start).utf8)) }

    public var acceptsAll: Bool { if case .words(let w) = rule { return w.isEmpty }; return false }

    func accepts(_ name: Slice<UnsafeBufferPointer<UInt8>>, scratch: inout [UInt8]) -> Bool {
        var fits = false
        Folding.fold(name, { folded in
            switch rule {
            case .words(let words): fits = words.allSatisfy { contains(folded, $0) }
            case .start(let start): fits = folded.starts(with: start)
            case .pattern(let pattern): fits = pattern.withUnsafeBufferPointer { matches(folded, $0) }
            }
        }, scratch: &scratch)
        return fits
    }

    /// For a single name; lists use the call above, which keeps its working memory.
    public func accepts(_ name: String) -> Bool {
        var name = name, scratch: [UInt8] = []
        return name.withUTF8 { accepts($0[...], scratch: &scratch) }
    }

    private func contains(_ text: UnsafeBufferPointer<UInt8>, _ word: [UInt8]) -> Bool {
        guard let base = text.baseAddress else { return false }
        return memmem(base, text.count, word, word.count) != nil
    }

    /// Walks both once and goes back only to the last "*", so a long name can't make it slow.
    private func matches(_ text: UnsafeBufferPointer<UInt8>, _ pattern: UnsafeBufferPointer<UInt8>) -> Bool {
        let any = UInt8(ascii: "*"), one = UInt8(ascii: "?")
        func isInsideCharacter(_ b: UInt8) -> Bool { b & 0xC0 == 0x80 }
        func step(_ i: Int) -> Int {
            var next = i + 1
            while next < text.count, isInsideCharacter(text[next]) { next += 1 }
            return next
        }
        var t = 0, p = 0, star = -1, back = 0
        while t < text.count {
            if p < pattern.count, pattern[p] == any { star = p; back = t; p += 1 }
            else if p < pattern.count, pattern[p] == one { t = step(t); p += 1 }
            else if p < pattern.count, pattern[p] == text[t] { t += 1; p += 1 }
            else if star >= 0 { back = step(back); t = back; p = star + 1 }
            else { return false }
        }
        while p < pattern.count, pattern[p] == any { p += 1 }
        return p == pattern.count
    }
}

extension Listing {
    /// Positions out of `order` whose names pass.
    func filter(_ order: [Int32], _ test: NameTest) -> [Int32] {
        var scratch: [UInt8] = []
        return names.withUnsafeBufferPointer { all in
            order.filter { test.accepts(all[bytes(Int($0))], scratch: &scratch) }
        }
    }
}
