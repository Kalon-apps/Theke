import AppKit
import BrowserCore

/// The palettes to choose from, the accent, and every single colour.
extension SettingsController {
    var paletteHelp: String {
        if !app.colorsFile.isEmpty { return "colors.toml overrides the theme. Remove that file to choose here." }
        let now = settings.palette
        if now != "auto", now != Product.command, app.findPalette(now) == nil { return "The theme “\(now)” was not found. \(Product.name)'s own is used." }
        return "To add themes made for Kalon or Noctalia, put them into \(Paths.short(app.surroundings.palettesFolder, home: app.surroundings.home))."
    }

    func palettes(_ item: SettingsPage.Item) -> [Part] {
        let row = item.row, now = settings.palette
        func title(_ name: String) -> String { PalettePair.names.contains(name) ? name.split(separator: "-").map(\.capitalized).joined(separator: " ") : name }
        var all: [(value: String, title: String, pair: PalettePair)] = [(Product.command, Product.name, .own)]
        if let kalon { all.insert(("auto", item.name(of: "auto"), kalon.palette), at: 0) }
        for name in PalettePair.names + app.ownPalettes.filter({ !PalettePair.names.contains($0) }) { if let pair = app.findPalette(name) { all.append((name, title(name), pair)) } }
        return all.map { value, title, pair in
            // Without Kalon the usual ones are Theke's own.
            let isUsual = value == "auto" || kalon == nil && value == Product.command
            let isOn = value == now || isUsual && now == "auto"
            return Part(kind: .palette(pair, title, isOn: isOn), name: "Color theme \(title)", act: { [weak self] _ in if !isOn { self?.change(row, to: isUsual ? nil : SettingRow.quoted(value)) } })
        }
    }

    private static let accents = [("Red", "#d9716b"), ("Orange", "#dd8d55"), ("Yellow", "#cda544"), ("Green", "#7fad6d"), ("Teal", "#55a8a0"), ("Blue", "#6596dc"), ("Purple", "#a084d6"), ("Pink", "#d17fb0")]
    func accent(_ item: SettingsPage.Item) -> [Part] {
        let row = item.row, now = settings.accent.lowercased()
        return SettingsController.accents.map { name, hex in
            Part(kind: .swatch(RGBA(hex: hex)!, isOn: now == hex), name: "Accent color \(name)", tip: name, act: { [weak self] _ in self?.change(row, to: SettingRow.quoted(hex)) })
        } + [hexField(now, hint: item.name(of: ""), name: "Accent color, \(now)") { [weak self] in self?.change([.init(section: row.section, name: row.name, value: $0.isEmpty ? nil : SettingRow.quoted($0))]) }]
    }
    private func hexField(_ now: String, hint: String, name: String, _ write: @escaping @MainActor (String) -> String?) -> Part {
        Part(kind: .field(now, hint: hint, width: 92), name: name, typed: { text in
            let hex = text.isEmpty || text.hasPrefix("#") ? text : "#" + text
            return hex.isEmpty || RGBA(hex: hex) != nil ? write(hex.lowercased()) : "Enter a color such as #8fb8a8."
        })
    }

    // MARK: Single colours

    var singleColours: SettingsList.Card {
        let id = "colors/single", isOpen = opened.contains(id), all = Palette.Role.allCases
        let shown = isOpen ? all : all.filter { settings.colors.always($0) != nil || kept.contains("colors.\($0.rawValue)") }
        return .init(title: "Individual Colors", lines: shown.map(line) + (shown.count < all.count || isOpen ? [more(id, isOpen ? "Show Less" : shown.isEmpty ? "Show All \(all.count) Colors" : "Show \(all.count - shown.count) More")] : []))
    }
    func singleColours(_ test: NameTest) -> SettingsList.Card? {
        let fitting = Palette.Role.allCases.filter { test.accepts("Colors Colours individual single color colour \(SettingsController.title($0)) \($0.rawValue) \($0.help)") }
        guard !fitting.isEmpty else { return nil }
        return .init(title: "Colors  ·  Individual Colors", open: { [weak self] in
            guard let self else { return }
            open(pages.firstIndex { $0.id == "colors" }!)
            opened.insert("colors/single")
            show()
            list.focus(on: "colors.\(fitting[0].rawValue)")
            list.leaveFocus()
        }, lines: fitting.map(line))
    }

    private static func title(_ role: Palette.Role) -> String {
        let words = role.rawValue.replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
    private func line(_ role: Palette.Role) -> SettingsList.Line {
        let own = settings.colors.always(role), title = SettingsController.title(role), now = app.look.palette[role]
        let write: @MainActor (String?) -> String? = { [weak self] in self?.change([.init(section: "colors", name: role.rawValue, value: $0.map(SettingRow.quoted))]) }
        var line = SettingsList.Line(id: "colors.\(role.rawValue)", title: title, help: role.help.prefix(1).uppercased() + role.help.dropFirst() + ".", parts: [
            Part(kind: .swatch(now, isOn: false), name: "\(title), \(now.hex)", act: { [weak self] _ in self?.list.press("colors.\(role.rawValue)", 1) }),
            hexField(own?.hex ?? "", hint: now.hex, name: "\(title), \(now.hex)") { write($0.isEmpty ? nil : $0) },
        ])
        if own != nil { line.reset = Part(kind: .reset, name: "\(title), reset to default", tip: "Reset to Default", act: { _ in _ = write(nil) }) }
        return line
    }
}
