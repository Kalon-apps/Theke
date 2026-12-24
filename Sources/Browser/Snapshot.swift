import AppKit
import BrowserCore

/// Draws a window into a picture without showing it, to check the design:
///   --snapshot FILE WIDTH HEIGHT [--folder PATH] [--press "j j z c"] [--dark | --light]
@MainActor enum Snapshot {
    static func run(_ arguments: [String], _ app: App) {
        guard let i = arguments.firstIndex(of: "--snapshot"), arguments.count > i + 3, let width = Double(arguments[i + 2]), let height = Double(arguments[i + 3]) else {
            print("--snapshot FILE WIDTH HEIGHT")
            exit(2)
        }
        func value(_ name: String) -> String? { arguments.firstIndex(of: name).flatMap { arguments.count > $0 + 1 ? arguments[$0 + 1] : nil } }
        let folder = value("--folder").map { Paths.expand($0, from: FileManager.default.currentDirectoryPath, home: app.surroundings.home) } ?? app.surroundings.home
        NSApp.mainMenu = app.makeMainMenu()
        app.readDisks()
        let controller = app.openWindow([folder], size: NSSize(width: width, height: height))
        settle()
        for key in (value("--press") ?? "").split(separator: " ") {
            Press.send(String(key), to: controller)
            settle()
        }
        guard let picture = picture(of: controller.window), let data = picture.representation(using: .png, properties: [:]) else { exit(1) }
        do { try data.write(to: URL(fileURLWithPath: arguments[i + 1])) } catch { print("\(error)"); exit(1) }
        exit(0)
    }

    /// Lets everything under way come to its end.
    static func settle(_ limit: Double = 10) {
        let end = Date(timeIntervalSinceNow: limit)
        var calm = 0
        while Date() < end, calm < 4 {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
            calm = Work.open == 0 ? calm + 1 : 0
        }
    }

    /// The whole window with its buttons.
    static func picture(of window: NSWindow) -> NSBitmapImageRep? {
        guard let view = window.contentView?.superview ?? window.contentView else { return nil }
        view.layoutSubtreeIfNeeded()
        let size = view.bounds.size
        guard let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        picture.size = size
        view.cacheDisplay(in: view.bounds, to: picture)
        return picture
    }
}

/// Key presses made by the program itself, written as in the settings. A longer word is typed letter by letter.
@MainActor enum Press {
    static func send(_ text: String, to controller: BrowserController) {
        if let chord = KeyChord(text) { return send(chord, to: controller) }
        for letter in text { if let chord = KeyChord(String(letter)) { send(chord, to: controller) } }
    }

    private static let codes: [String: (UInt16, String)] = [
        "return": (36, "\r"), "tab": (48, "\t"), "space": (49, " "), "backspace": (51, "\u{7f}"), "escape": (53, "\u{1b}"), "left": (123, "\u{f702}"), "right": (124, "\u{f703}"),
        "down": (125, "\u{f701}"), "up": (126, "\u{f700}"), "home": (115, "\u{f729}"), "end": (119, "\u{f72b}"), "pageup": (116, "\u{f72c}"), "pagedown": (121, "\u{f72d}"),
        "f1": (122, "\u{f704}"), "f5": (96, "\u{f708}"), "f8": (100, "\u{f70b}"), "f9": (101, "\u{f70c}"),
    ]

    static func event(_ chord: KeyChord, in window: NSWindow) -> NSEvent? {
        var flags: NSEvent.ModifierFlags = []
        if chord.modifiers.contains(.command) { flags.insert(.command) }
        if chord.modifiers.contains(.option) { flags.insert(.option) }
        if chord.modifiers.contains(.control) { flags.insert(.control) }
        if chord.modifiers.contains(.shift) { flags.insert(.shift) }
        // 200 is no key of any keyboard, so only the characters count.
        let (code, written) = codes[chord.key] ?? (200, chord.modifiers.contains(.shift) ? chord.key.uppercased() : chord.key)
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                characters: written, charactersIgnoringModifiers: written, isARepeat: false, keyCode: code)
    }

    private static func send(_ chord: KeyChord, to controller: BrowserController) {
        guard let event = event(chord, in: controller.window) else { return }
        if !controller.window.performKeyEquivalent(with: event) { controller.window.sendEvent(event) }
    }
}
