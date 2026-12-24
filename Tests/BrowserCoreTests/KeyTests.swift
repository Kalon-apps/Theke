import Testing
@testable import BrowserCore

@Suite struct KeyTests {
    private let map = KeyMap()
    private func seq(_ s: String) -> KeySequence { KeySequence(keys: s)! }

    @Test func everyCommandHasATitleAndKeysThatCanBeRead() {
        for c in Command.allCases {
            #expect(!c.title.isEmpty && !c.info.keys.isEmpty)
            for k in c.info.keys { #expect(KeySequence(keys: k) != nil, "\(k)") }
        }
        #expect(Set(Command.allCases.map(\.title)).count == Command.allCases.count)
    }
    @Test func noTwoCommandsShareAKey() {
        var all: [(KeySequence, Command)] = []
        for c in Command.allCases { for k in c.info.keys { all.append((seq(k), c)) } }
        for (i, a) in all.enumerated() { for b in all[(i + 1)...] { #expect(!a.0.starts(with: b.0) && !b.0.starts(with: a.0), "\(a) \(b)") } }
    }
    @Test func waysToWriteAKey() {
        #expect(KeyChord("G") == KeyChord("shift+g"))
        #expect(KeyChord("CMD+Shift+T") == KeyChord("cmd+shift+t"))
        #expect(KeyChord("+")?.key == "+" && KeyChord("cmd++")?.key == "+" && KeyChord("cmd++")?.modifiers == .command)
        #expect(KeyChord("esc") == KeyChord("escape"))
        for bad in ["", "foo", "cmd+", "x+a", "cmd+foo"] { #expect(KeyChord(bad) == nil, "\(bad)") }
        #expect(KeySequence(keys: "") == nil && KeySequence(keys: "g foo") == nil)
        #expect(seq("cmd+shift+t").symbols == "⇧⌘T" && seq("g G").symbols == "g G" && seq("return").symbols == "↩" && seq("ctrl+d").symbols == "⌃D")
    }
    @Test func whatAPressCanMean() {
        func command(_ typed: String, _ plain: String, _ m: KeyChord.Modifiers) -> Command? {
            var r = KeyReader()
            if case .command(let c) = r.press(KeyChord.possible(named: nil, typed: typed, plain: plain, modifiers: m), map) { return c }
            return nil
        }
        #expect(command("?", "/", .shift) == .show_keys)
        #expect(command("/", "/", []) == .filter)
        // The same signs on a German keyboard.
        #expect(command("?", "ß", .shift) == .show_keys)
        #expect(command("/", "7", .shift) == .filter)
        #expect(command("G", "g", .shift) == .last)
        #expect(command(">", ".", [.command, .shift]) == .toggle_hidden)
        #expect(command("{", "[", [.command, .shift]) == .previous_tab)
        // Caps lock is not Shift.
        #expect(command("J", "J", []) == .down)
    }
    @Test func aSequenceWaitsAndCanBeDropped() {
        var r = KeyReader()
        #expect(r.press(seq("g"), map) == .waiting)
        #expect(r.press(seq("g"), map) == .command(.first))
        #expect(r.press(seq("g"), map) == .waiting)
        #expect(r.press(seq("escape"), map) == .dropped)
        #expect(r.press(seq("escape"), map) == .command(.clear))
        #expect(r.press(seq("%"), map) == .unknown)
        #expect(map.continuations(of: seq("g")).contains { $0.keys == "h" && $0.command == .go_home })
    }
    @Test func ownKeysWin() {
        let own = KeyMap(own: [.down: [seq("n")], .refresh: [seq("g")], .quit: []])
        #expect(own.command(for: seq("n")) == .down)
        #expect(own.command(for: seq("j")) == nil)
        #expect(own.command(for: seq("g")) == .refresh)
        #expect(own.command(for: seq("g g")) == nil && own.command(for: seq("home")) == .first)
        #expect(own.keys(for: .quit).isEmpty)
    }
    @Test func lettersCanTypeInstead() {
        let typing = KeyMap(lettersType: true)
        for k in ["j", "/", "g g", "?", "G"] { #expect(typing.command(for: seq(k)) == nil && !typing.isBeginning(Array(seq(k).prefix(1)))) }
        for (k, c) in [("down", Command.down), ("return", .open), ("space", .quick_preview), ("cmd+t", .new_tab), ("f1", .show_keys)] {
            #expect(typing.command(for: seq(k)) == c)
        }
    }
}
