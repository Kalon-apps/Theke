/// One key with the keys held down beside it, written as "cmd+shift+t", "G" or "space".
public struct KeyChord: Hashable, Sendable {
    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let command = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let control = Modifiers(rawValue: 4)
        public static let shift = Modifiers(rawValue: 8)
    }

    /// A character, or a name such as "return".
    public let key: String
    public let modifiers: Modifiers

    public static let names: [String: String] = [
        "return": "↩", "escape": "esc", "tab": "⇥", "space": "Space", "backspace": "⌫", "forwarddelete": "⌦", "left": "←", "right": "→",
        "up": "↑", "down": "↓", "home": "↖", "end": "↘", "pageup": "⇞", "pagedown": "⇟", "f1": "F1", "f2": "F2", "f3": "F3", "f4": "F4", "f5": "F5",
        "f6": "F6", "f7": "F7", "f8": "F8", "f9": "F9", "f10": "F10", "f11": "F11", "f12": "F12",
    ]
    private static let otherNames = ["enter": "return", "esc": "escape", "delete": "backspace"]

    /// Capital letters are the letter with Shift. Other characters are taken as typed: "?" needs no Shift in its name.
    init(key: String, modifiers: Modifiers) {
        let isLetter = key.count == 1 && key.lowercased() != key.uppercased()
        self.key = isLetter ? key.lowercased() : key
        self.modifiers = isLetter && key != key.lowercased() ? modifiers.union(.shift) : modifiers
    }

    /// nil if it can't be read.
    public init?(_ text: String) {
        var parts = text.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        // "+" itself is a key: "+" and "cmd++".
        if text == "+" || text.hasSuffix("++") { parts.removeLast(2); parts.append("+") }
        guard var key = parts.popLast(), !key.isEmpty else { return nil }
        var modifiers: Modifiers = []
        for part in parts {
            switch part.lowercased() {
            case "cmd", "command": modifiers.insert(.command)
            case "alt", "opt", "option": modifiers.insert(.option)
            case "ctrl", "control": modifiers.insert(.control)
            case "shift": modifiers.insert(.shift)
            default: return nil
            }
        }
        if key.count > 1 {
            key = key.lowercased()
            key = KeyChord.otherNames[key] ?? key
            guard KeyChord.names[key] != nil else { return nil }
        }
        self.init(key: key, modifiers: modifiers)
    }

    /// The chords one press can stand for. `typed` is the character with Shift, `plain` the one without.
    public static func possible(named: String?, typed: String, plain: String, modifiers: Modifiers) -> [KeyChord] {
        if let named { return [KeyChord(key: named, modifiers: modifiers)] }
        guard typed.count == 1 || plain.count == 1 else { return [] }
        // A letter is the same key with and without Shift; other keys give another character.
        let letter = plain.lowercased()
        if letter == typed.lowercased(), letter != plain.uppercased() { return [KeyChord(key: letter, modifiers: modifiers)] }
        return [KeyChord(key: typed, modifiers: modifiers.subtracting(.shift)), KeyChord(key: plain, modifiers: modifiers)]
    }

    /// Would write a character if a text field had it.
    public var isText: Bool { modifiers.isDisjoint(with: [.command, .control, .option]) && key.count == 1 }

    /// As written in the settings: "cmd+shift+t", "G", "?".
    public var written: String {
        let isLetter = key.count == 1 && key.lowercased() != key.uppercased()
        if isLetter, modifiers == .shift { return key.uppercased() }
        let names: [(Modifiers, String)] = [(.command, "cmd+"), (.control, "ctrl+"), (.option, "alt+"), (.shift, "shift+")]
        return names.filter { modifiers.contains($0.0) }.map(\.1).joined() + (key == " " ? "space" : key)
    }

    /// Who has this key already, if a program never gets it or should leave it alone.
    public var takenBy: String? {
        if modifiers.contains(.option), modifiers.isDisjoint(with: [.command, .control]) { return "Option with a key alone is used by window managers and types special characters" }
        return KeyChord.ofMacOS.contains(self) ? "\(spelled) is used by macOS" : nil
    }
    private static let ofMacOS = Set([
        "cmd+tab", "cmd+shift+tab", "cmd+space", "cmd+alt+space", "cmd+ctrl+space", "cmd+`", "cmd+h", "cmd+alt+h", "cmd+m", "cmd+shift+3", "cmd+shift+4", "cmd+shift+5", "cmd+shift+6",
        "cmd+ctrl+q", "cmd+shift+q", "cmd+alt+escape", "cmd+alt+d", "ctrl+up", "ctrl+down", "ctrl+left", "ctrl+right",
    ].map { KeyChord($0)! })

    /// What a press is called when it is chosen as a key: with Cmd or Ctrl by the key itself ("cmd+shift+1"), alone by what it writes ("?").
    public static func chosen(_ possible: [KeyChord]) -> KeyChord? {
        guard let first = possible.first else { return nil }
        return first.modifiers.isDisjoint(with: [.command, .control, .option]) || possible.count == 1 ? first : possible[1]
    }

    /// As macOS shows them in menus: "⇧⌘T", "G", "?".
    public var symbols: String {
        let isLetter = key.count == 1 && key.lowercased() != key.uppercased()
        if isLetter, modifiers.isSubset(of: .shift) { return modifiers.contains(.shift) ? key.uppercased() : key }
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + (KeyChord.names[key] ?? key.uppercased())
    }

    /// Written out: "Shift + Cmd + T", "Page Down", "G".
    public var spelled: String {
        let names: [(Modifiers, String)] = [(.control, "Ctrl"), (.option, "Option"), (.shift, "Shift"), (.command, "Cmd")]
        return (names.filter { modifiers.contains($0.0) }.map(\.1) + [KeyChord.words[key] ?? key.uppercased()]).joined(separator: " + ")
    }
    private static let words = [
        "return": "Return", "escape": "Esc", "tab": "Tab", "space": "Space", "backspace": "Backspace", "forwarddelete": "Forward Delete",
        "left": "Left Arrow", "right": "Right Arrow", "up": "Up Arrow", "down": "Down Arrow", "home": "Home", "end": "End", "pageup": "Page Up", "pagedown": "Page Down",
        // Too small to be read, or taken for a sign between two keys.
        "+": "Plus", "-": "Minus", "=": "Equals", ",": "Comma", ".": "Period", "/": "Slash", "`": "Backtick",
    ]
}

/// One key or several after each other, written with spaces: "g g".
public typealias KeySequence = [KeyChord]

extension KeySequence {
    public init?(keys text: String) {
        let chords = text.split(separator: " ").map { KeyChord(String($0)) }
        guard !chords.isEmpty, chords.allSatisfy({ $0 != nil }) else { return nil }
        self = chords.compactMap { $0 }
    }
    public var symbols: String { map(\.symbols).joined(separator: " ") }
    /// "G then H" for two that are pressed one after the other.
    public var spelled: String { map(\.spelled).joined(separator: " then ") }
    public var written: String { map(\.written).joined(separator: " ") }
    /// One would never get to the other.
    public func collides(with other: KeySequence) -> Bool { starts(with: other) || other.starts(with: self) }
}

/// Which key does what.
public struct KeyMap: Sendable {
    private var commands: [KeySequence: Command] = [:]
    private var sequences: [Command: [KeySequence]] = [:]
    private var beginnings: Set<KeySequence> = []

    /// `own` are the user's keys. They win over the usual ones; a command they name keeps none of its usual keys.
    /// Usually letters type a name; with `vim` they are keys as well.
    public init(own: [Command: [KeySequence]] = [:], vim: Bool = false, returnRenames: Bool = false) {
        let taken = own.values.flatMap { $0 }
        for command in Command.all {
            let keys = own[command] ?? KeyMap.usual(command, vim: vim, returnRenames: returnRenames).filter { key in !taken.contains { $0.collides(with: key) } }
            sequences[command] = keys
            for key in keys {
                commands[key] = command
                for n in 1..<max(1, key.count) { beginnings.insert(Array(key[..<n])) }
            }
        }
    }

    /// The keys a command has without any settings.
    static func usual(_ command: Command, vim: Bool, returnRenames: Bool = false) -> [KeySequence] {
        var keys = (vim ? command.info.vim : []) + command.info.keys
        if returnRenames {
            if command == .open { keys.removeAll { $0 == "return" } }
            if command == .rename { keys.append("return") }
        }
        return keys.map { KeySequence(keys: $0)! }
    }

    public func command(for keys: KeySequence) -> Command? { commands[keys] }
    /// Commands that would lose a key if this one went to another.
    public func commands(collidingWith keys: KeySequence) -> [Command] { Command.all.filter { self.keys(for: $0).contains { $0.collides(with: keys) } } }
    public func isBeginning(_ keys: KeySequence) -> Bool { beginnings.contains(keys) }
    public func keys(for command: Command) -> [KeySequence] { sequences[command] ?? [] }

    /// What can follow, for the hint while a sequence is open.
    public func continuations(of keys: KeySequence) -> [(keys: String, command: Command)] {
        Command.all.flatMap { command in
            self.keys(for: command).filter { $0.count > keys.count && $0.starts(with: keys) }
                .map { (Array($0[keys.count...]).spelled, command) }
        }
    }
}

/// Follows the keys as they are pressed and remembers the beginning of a sequence.
public struct KeyReader: Sendable {
    public enum Outcome: Equatable, Sendable { case command(Command), waiting, dropped, unknown }
    public private(set) var begun: KeySequence = []
    public init() {}

    public mutating func press(_ possible: [KeyChord], _ map: KeyMap) -> Outcome {
        let before = begun
        begun = []
        for chord in possible {
            if let command = map.command(for: before + [chord]) { return .command(command) }
        }
        for chord in possible where map.isBeginning(before + [chord]) {
            begun = before + [chord]
            return .waiting
        }
        return before.isEmpty ? .unknown : .dropped
    }

    public mutating func reset() { begun = [] }
}
