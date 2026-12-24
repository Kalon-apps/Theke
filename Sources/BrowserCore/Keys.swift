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
    var isText: Bool { modifiers.isDisjoint(with: [.command, .control, .option]) && key.count == 1 }

    /// As shown in menus: "⇧⌘T", "G", "?".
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
}

/// Which key does what.
public struct KeyMap: Sendable {
    private var commands: [KeySequence: Command] = [:]
    private var sequences: [Command: [KeySequence]] = [:]
    private var beginnings: Set<KeySequence> = []

    /// `own` are the user's keys. They win over the usual ones; a command they name keeps none of its usual keys.
    /// With `lettersType`, keys that would write a character are left for the filter or the search.
    public init(own: [Command: [KeySequence]] = [:], lettersType: Bool = false) {
        func collides(_ a: KeySequence, _ b: KeySequence) -> Bool { a.starts(with: b) || b.starts(with: a) }
        let taken = own.values.flatMap { $0 }
        for command in Command.allCases {
            let usual = command.info.keys.map { KeySequence(keys: $0)! }
            var keys = own[command] ?? usual.filter { key in !taken.contains { collides($0, key) } }
            if lettersType {
                // The letters type, so Control goes with the first one, as far as that key is free.
                let letters = keys.filter { $0[0].isText }
                keys = keys.filter { !$0[0].isText }
                if keys.isEmpty {
                    keys = letters.map { [KeyChord(key: $0[0].key, modifiers: $0[0].modifiers.union(.control))] + $0.dropFirst() }
                        .filter { key in !taken.contains { collides($0, key) } && !Command.allCases.contains { other in other.info.keys.contains { collides(KeySequence(keys: $0)!, key) } } }
                }
            }
            sequences[command] = keys
            for key in keys {
                commands[key] = command
                for n in 1..<max(1, key.count) { beginnings.insert(Array(key[..<n])) }
            }
        }
    }

    public func command(for keys: KeySequence) -> Command? { commands[keys] }
    public func isBeginning(_ keys: KeySequence) -> Bool { beginnings.contains(keys) }
    public func keys(for command: Command) -> [KeySequence] { sequences[command] ?? [] }

    /// What can follow, for the hint while a sequence is open.
    public func continuations(of keys: KeySequence) -> [(keys: String, command: Command)] {
        Command.allCases.flatMap { command in
            self.keys(for: command).filter { $0.count > keys.count && $0.starts(with: keys) }
                .map { (Array($0[keys.count...]).symbols, command) }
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
