import AppKit
import BrowserCore

/// How each kind of setting is shown and changed.
extension SettingsController {
    typealias Part = SettingsList.Part

    func line(_ item: SettingsPage.Item) -> SettingsList.Line {
        let why = item.waits(settings), row = item.row
        var line = SettingsList.Line(id: row.key, title: item.title, help: why ?? (row.key == "look.palette" ? paletteHelp : item.help), isDim: why != nil, parts: parts(item))
        if !row.isUsual(settings) {
            line.reset = Part(kind: .reset, name: "\(item.title), back to the usual value", tip: "Back to the usual value", act: { [weak self] _ in self?.change(row, to: nil) })
        }
        return line
    }

    private func parts(_ item: SettingsPage.Item) -> [Part] {
        let row = item.row
        switch row.control {
        case .flag:
            let isOn = row.write(settings) == "true"
            let turn: @MainActor (Bool) -> Void = { [weak self] on in if on != isOn { self?.change(row, to: on ? "true" : "false") } }
            return [Part(kind: .flag(isOn), name: "\(item.title), \(isOn ? "on" : "off")", act: { _ in turn(!isOn) }, step: { turn($0 > 0) })]
        case .number(let range): return number(item, range)
        case .choice(let values): return choice(item, values)
        case .list(let known): return known.isEmpty ? [words(item)] : chips(item, known)
        case .text:
            switch row.key {
            case "look.font", "look.mono_font": return [font(item)]
            case "look.palette": return palettes(item)
            case "look.accent": return accent(item)
            case "general.start_in": return start(item)
            default: return [text(item)]
            }
        }
    }

    // MARK: Numbers

    private func number(_ item: SettingsPage.Item, _ range: ClosedRange<Double>) -> [Part] {
        let row = item.row, now = Double(row.write(settings)) ?? range.lowerBound, length = range.upperBound - range.lowerBound
        let field = Part(kind: .field(SettingRow.plain(now), hint: "", width: 64), name: "\(item.title), \(SettingRow.plain(now))", typed: { [weak self] text in
            guard let new = Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)), range.contains(new) else { return "Type \(row.accepts)." }
            self?.change(row, to: SettingRow.plain(new))
            return nil
        })
        // On a slider for thousands one would never meet the number one wants.
        guard length <= 1000 else { return [field] }
        let slider = Part(kind: .slider((now - range.lowerBound) / length), name: "\(item.title), \(SettingRow.plain(now))", step: { [weak self] step in
            let new = min(range.upperBound, max(range.lowerBound, now + Double(step)))
            if new != now { self?.change(row, to: SettingRow.plain(new)) }
        }, drag: { [weak self] part, isDone in
            let new = SettingRow.plain((range.lowerBound + part * length).rounded())
            if isDone { self?.change(row, to: new) } else { self?.app.tryOut(row, new) }
        })
        return [slider, field]
    }

    // MARK: One of several

    private func choice(_ item: SettingsPage.Item, _ values: [String]) -> [Part] {
        let row = item.row, now = row.texts(settings)[0]
        let take: @MainActor (Int) -> Void = { [weak self] i in if values.indices.contains(i), values[i] != now { self?.change(row, to: SettingRow.quoted(values[i])) } }
        let step: @MainActor (Int) -> Void = { step in values.firstIndex(of: now).map { take($0 + step) } }
        if values.count > 4 {
            return [Part(kind: .choice(item.name(of: now)), name: "\(item.title), \(item.name(of: now))", act: { [weak self] rect in
                self?.popUp(values.enumerated().map { i, value in MenuLine(item.name(of: value), isOn: value == now) { take(i) } }, rect)
            }, step: step)]
        }
        return values.enumerated().map { i, value in
            Part(kind: .segment(item.name(of: value), isOn: value == now), name: "\(item.title), \(item.name(of: value))", act: { _ in take(i) }, step: step)
        }
    }

    private func popUp(_ lines: [NSMenuItem?], _ rect: CGRect) { app.outside.popUp(.make("", lines), at: NSPoint(x: rect.minX, y: rect.maxY + 4), in: list) }

    private func font(_ item: SettingsPage.Item) -> Part {
        let row = item.row, now = row.texts(settings)[0], name = now.isEmpty ? item.name(of: "") : now
        return Part(kind: .choice(name), name: "\(item.title), \(name)", act: { [weak self] rect in
            @MainActor func line(_ title: String, _ value: String) -> NSMenuItem { MenuLine(title, isOn: value == now) { [weak self] in self?.change(row, to: value.isEmpty ? nil : SettingRow.quoted(value)) } }
            let isMono = row.name == "mono_font", manager = NSFontManager.shared
            let families = manager.availableFontFamilies.filter { !$0.hasPrefix(".") && (!isMono || manager.font(withFamily: $0, traits: [], weight: 5, size: 12)?.isFixedPitch == true) }
            self?.popUp([line(item.name(of: ""), ""), nil] + families.map { line($0, $0) }, rect)
        })
    }

    // MARK: Texts

    private func text(_ item: SettingsPage.Item) -> Part {
        let row = item.row, now = row.texts(settings)[0]
        return Part(kind: .field(now, hint: item.name(of: ""), width: 220), name: "\(item.title), \(now)", typed: { [weak self] text in self?.take(row, SettingRow.quoted(text)) })
    }
    private func words(_ item: SettingsPage.Item) -> Part {
        let row = item.row, now = row.texts(settings).joined(separator: " ")
        return Part(kind: .field(now, hint: "None", width: 300), name: "\(item.title), \(now)", typed: { [weak self] text in self?.take(row, SettingRow.write(text.split(separator: " ").map(String.init))) })
    }
    /// Writes what was typed if it fits, or says what would.
    private func take(_ row: SettingRow, _ written: String) -> String? {
        var scratch = settings
        guard row.take(written, into: &scratch) else { return "This must be \(row.accepts)." }
        return change([.init(section: row.section, name: row.name, value: written)])
    }

    /// Home, the last tabs, or any folder.
    private func start(_ item: SettingsPage.Item) -> [Part] {
        let row = item.row, now = settings.startIn, isFolder = now != "home" && now != "last"
        return ["home", "last"].map { value in
            Part(kind: .segment(item.name(of: value), isOn: now == value), name: "\(item.title), \(item.name(of: value))", act: { [weak self] _ in self?.change(row, to: SettingRow.quoted(value)) })
        } + [Part(kind: .field(isFolder ? now : "", hint: "A folder", width: 150), name: "\(item.title), a folder", typed: { [weak self] text in text.isEmpty ? nil : self?.take(row, SettingRow.quoted(text)) })]
    }

    // MARK: Several of many

    /// Those that are on in their order, then the others. One that is switched on goes to the end.
    private func chips(_ item: SettingsPage.Item, _ known: [String]) -> [Part] {
        let row = item.row, now = row.texts(settings), isFree = row.key == "sidebar.places"
        func title(_ value: String) -> String { known.contains(value) ? item.name(of: value) : Paths.name(value) }
        var parts = (now + known.filter { !now.contains($0) }).map { value in
            let isOn = now.contains(value)
            let turn: @MainActor () -> Void = { [weak self] in self?.change(row, to: SettingRow.write(isOn ? now.filter { $0 != value } : now + [value])) }
            return Part(kind: .chip(title(value), isOn: isOn), name: "\(item.title), \(title(value)), \(isOn ? "on" : "off")", tip: known.contains(value) ? "" : value, act: { _ in turn() }, remove: isOn ? turn : nil)
        }
        if isFree {
            parts.append(Part(kind: .field("", hint: "Another folder", width: 150), name: "\(item.title), another folder", typed: { [weak self] text in
                guard !text.isEmpty else { return nil }
                guard text.hasPrefix("/") || text.hasPrefix("~") else { return "A folder begins with / or with ~ for Home." }
                return self?.change([.init(section: row.section, name: row.name, value: SettingRow.write(now.filter { $0 != text } + [text]))])
            }))
        }
        return parts
    }
}
