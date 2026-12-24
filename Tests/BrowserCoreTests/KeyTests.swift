import Testing
@testable import BrowserCore

@Suite struct KeyTests {
    private let map = KeyMap(vim: true)
    private func seq(_ s: String) -> KeySequence { KeySequence(keys: s)! }

    @Test func everyCommandHasATitleAndKeysThatCanBeRead() {
        for c in Command.all {
            #expect(!c.title.isEmpty && (c == .about || !(c.info.keys + c.info.vim).isEmpty))
            for k in c.info.keys + c.info.vim { #expect(KeySequence(keys: k) != nil, "\(k)") }
        }
        #expect(Set(Command.all.map(\.title)).count == Command.all.count)
    }
    @Test func noTwoCommandsShareAKey() {
        var all: [(KeySequence, Command)] = []
        for c in Command.allCases { for k in c.info.keys + c.info.vim { all.append((seq(k), c)) } }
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
        let own = KeyMap(own: [.down: [seq("n")], .refresh: [seq("g")], .quit: []], vim: true)
        #expect(own.command(for: seq("n")) == .down)
        #expect(own.command(for: seq("j")) == nil)
        #expect(own.command(for: seq("g")) == .refresh)
        #expect(own.command(for: seq("g g")) == nil && own.command(for: seq("home")) == .first)
        #expect(own.keys(for: .quit).isEmpty)
    }
    @Test func ownLettersWinInNormalModeToo() {
        let own = KeyMap(own: [.down: [seq("j")]])
        #expect(own.command(for: seq("j")) == .down && own.command(for: seq("down")) == nil && own.command(for: seq("up")) == .up)
    }
    @Test func usuallyNoKeyThatWritesIsACommand() {
        let usual = KeyMap()
        for c in Command.all {
            for keys in usual.keys(for: c) { #expect(!keys[0].isText && keys.count == 1, "\(c) \(keys.symbols)") }
        }
        #expect(usual.command(for: seq("space")) == .quick_preview && usual.command(for: seq("backspace")) == nil)
    }
    @Test func optionAloneBelongsToTheWindowManager() {
        for map in [KeyMap(), KeyMap(vim: true)] {
            for c in Command.all { for chord in map.keys(for: c).joined() { #expect(!chord.modifiers.contains(.option) || !chord.modifiers.isDisjoint(with: [.command, .control]), "\(c)") } }
        }
    }
    @Test func theUsualKeysOfTheMac() {
        let all: [(String, Command)] = [
            ("cmd+shift+p", .command_palette), ("cmd+t", .new_tab), ("cmd+w", .close_tab), ("cmd+shift+t", .reopen_tab), ("cmd+r", .rename), ("f2", .rename),
            ("cmd+c", .copy_files), ("cmd+x", .cut_files), ("cmd+v", .paste), ("cmd+z", .undo), ("cmd+shift+z", .redo), ("cmd+a", .select_all),
            ("cmd+backspace", .trash), ("cmd+shift+n", .new_folder), ("cmd+n", .new_window), ("cmd+f", .filter), ("cmd+shift+f", .search),
            ("cmd+l", .edit_path), ("cmd+shift+g", .edit_path), ("cmd+[", .back), ("cmd+]", .forward), ("cmd+up", .parent_folder), ("cmd+down", .open),
            ("cmd+1", .tab_1), ("cmd+8", .tab_8), ("cmd+9", .last_tab), ("ctrl+tab", .next_tab), ("ctrl+shift+tab", .previous_tab), ("cmd+shift+.", .toggle_hidden),
            ("cmd+b", .toggle_sidebar), ("cmd+alt+p", .toggle_preview), ("cmd+,", .open_settings), ("cmd+d", .duplicate), ("return", .open), ("escape", .clear),
            ("left", .parent_folder), ("right", .enter_folder), ("cmd+/", .show_keys), ("cmd+q", .quit), ("f5", .refresh), ("cmd+shift+1", .view_list), ("cmd+shift+2", .view_columns),
        ]
        for map in [KeyMap(), KeyMap(vim: true)] { for (k, c) in all { #expect(map.command(for: seq(k)) == c, "\(k)") } }
    }
}

/// Keys that are chosen by pressing them.
@Suite struct ChosenKeyTests {
    @Test func everyKeyIsWrittenAsItIsRead() {
        for command in Command.allCases { for text in command.info.keys + command.info.vim { #expect(KeySequence(keys: text)!.written == text.replacingOccurrences(of: "ctrl+cmd", with: "cmd+ctrl")) } }
        for text in ["cmd++", "+", "\"", "\\", "cmd+shift+forwarddelete"] { #expect(KeySequence(keys: KeySequence(keys: text)!.written) == KeySequence(keys: text)) }
    }
    @Test func noUsualKeyBelongsToSomebodyElse() {
        for command in Command.allCases { for text in command.info.keys + command.info.vim { for chord in KeySequence(keys: text)! { #expect(chord.takenBy == nil, "\(text)") } } }
        for text in ["alt+j", "alt+shift+j", "cmd+tab", "cmd+space", "cmd+h", "cmd+shift+4", "ctrl+left"] { #expect(KeyChord(text)!.takenBy != nil, "\(text)") }
        #expect(KeyChord("cmd+alt+j")!.takenBy == nil)
    }
    @Test func aPressIsCalledByItsKeyOrByWhatItWrites() {
        #expect(KeyChord.chosen(KeyChord.possible(named: nil, typed: "!", plain: "1", modifiers: [.command, .shift]))?.written == "cmd+shift+1")
        #expect(KeyChord.chosen(KeyChord.possible(named: nil, typed: "?", plain: "/", modifiers: .shift))?.written == "?")
        #expect(KeyChord.chosen(KeyChord.possible(named: nil, typed: "T", plain: "t", modifiers: [.command, .shift]))?.written == "cmd+shift+t")
        #expect(KeyChord.chosen(KeyChord.possible(named: "return", typed: "", plain: "", modifiers: []))?.written == "return")
    }
    @Test func whoLosesAKey() {
        let map = KeyMap(vim: true)
        #expect(map.commands(collidingWith: KeySequence(keys: "cmd+t")!) == [.new_tab])
        #expect(map.commands(collidingWith: KeySequence(keys: "g")!).contains(.first) && map.commands(collidingWith: KeySequence(keys: "cmd+j")!).isEmpty)
    }
    /// Whatever a person wants on whatever key: each command, written into the file, in both ways of typing.
    @Test(arguments: [false, true]) func everyCommandTakesAnotherKey(vim: Bool) throws {
        for command in Command.all {
            let own = try Settings.parse("[keys]\n\(command.rawValue) = [\"cmd+ctrl+alt+shift+j\", \"f7\"]\n").keys, map = KeyMap(own: own, vim: vim)
            #expect(map.keys(for: command).map(\.written).count == 2 && map.command(for: KeySequence(keys: "f7")!) == command && map.command(for: KeySequence(keys: "cmd+ctrl+alt+shift+j")!) == command, "\(command)")
            for old in KeyMap(vim: vim).keys(for: command) { #expect(map.command(for: old) == nil, "\(command) still has \(old.written)") }
            #expect(KeyMap(own: try Settings.parse("[keys]\n\(command.rawValue) = []\n").keys, vim: vim).keys(for: command).isEmpty, "\(command) without a key")
        }
    }
}
