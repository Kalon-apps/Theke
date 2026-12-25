import AppKit
import BrowserCore

extension KeyChord {
    private static let named: [UInt16: String] = [
        36: "return", 76: "return", 48: "tab", 49: "space", 51: "backspace", 53: "escape", 117: "forwarddelete", 123: "left", 124: "right", 125: "down", 126: "up",
        115: "home", 119: "end", 116: "pageup", 121: "pagedown", 122: "f1", 120: "f2", 99: "f3", 118: "f4", 96: "f5", 97: "f6", 98: "f7", 100: "f8",
        101: "f9", 109: "f10", 103: "f11", 111: "f12",
    ]

    /// What a press can mean, with the characters of the user's own keyboard.
    static func possible(_ event: NSEvent) -> [KeyChord] {
        var modifiers: Modifiers = []
        if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
        if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
        if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
        if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
        if let name = named[event.keyCode] { return possible(named: name, typed: "", plain: "", modifiers: modifiers) }
        let typed = event.charactersIgnoringModifiers ?? "", plain = event.characters(byApplyingModifiers: []) ?? typed
        var all = possible(named: nil, typed: typed, plain: plain.isEmpty ? typed : plain, modifiers: modifiers)
        // On a Greek or Russian keyboard the letters are taken by their place, as on an American one.
        if let letter = typed.unicodeScalars.first, letter.value >= 0x370, letter.value < 0xF700, let (small, large) = american(event.keyCode) {
            all += possible(named: nil, typed: modifiers.contains(.shift) ? large : small, plain: small, modifiers: modifiers)
        }
        // On some keyboards a sign such as "[" needs Option.
        if modifiers.contains(.option), let written = event.characters, written.count == 1, written != typed {
            all += possible(named: nil, typed: written, plain: written, modifiers: modifiers.subtracting([.option, .shift]))
        }
        return all
    }

    private static let places: [Character?] = Array("asdfhgzxcv?bqweryt123465=97-80]ou[ip?lj'k;\\,/nm.").map { $0 == "?" ? nil : $0 }
    private static let shifted: [Character: Character] = ["1": "!", "2": "@", "3": "#", "4": "$", "5": "%", "6": "^", "7": "&", "8": "*", "9": "(", "0": ")", "=": "+", "-": "_",
                                                          "[": "{", "]": "}", "'": "\"", ";": ":", "\\": "|", ",": "<", ".": ">", "/": "?"]
    /// What is written on a key of an American keyboard, alone and with Shift.
    static func american(_ code: UInt16) -> (String, String)? {
        guard Int(code) < places.count, let sign = places[Int(code)] else { return nil }
        return (String(sign), shifted[sign].map(String.init) ?? sign.uppercased())
    }

    /// The key of an entry that isn't ours.
    @MainActor init?(of item: NSMenuItem) {
        // Arrows and the like have no character that could be read.
        guard let sign = item.keyEquivalent.unicodeScalars.first, sign.value > 0x20, sign.value != 0x7F, sign.value < 0xF700 else { return nil }
        let flags = item.keyEquivalentModifierMask, names = [(NSEvent.ModifierFlags.command, "cmd"), (.option, "alt"), (.control, "ctrl"), (.shift, "shift")]
        self.init((names.filter { flags.contains($0.0) }.map(\.1) + [item.keyEquivalent]).joined(separator: "+"))
    }

    /// For the menus, which show one key beside each command.
    var menuKey: (key: String, modifiers: NSEvent.ModifierFlags)? {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if key.count == 1 { return (key, flags) }
        let special: [String: Int] = ["up": NSUpArrowFunctionKey, "down": NSDownArrowFunctionKey, "left": NSLeftArrowFunctionKey, "right": NSRightArrowFunctionKey]
        if key == "return" { return ("\r", flags) }
        if key == "backspace" { return ("\u{8}", flags) }
        return special[key].map { (String(UnicodeScalar($0)!), flags) }
    }
}
