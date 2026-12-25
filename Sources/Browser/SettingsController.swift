import AppKit
import BrowserCore

/// The settings window. It is made when it is opened and nothing of it stays when it is closed. What it changes goes into
/// config.toml, and from there into all windows; what is changed in the file shows up here.
@MainActor final class SettingsController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    unowned let app: App
    let window = SettingsWindow()
    let pages = SettingsPage.all()
    private(set) var page = 0
    let side: SettingsSide
    let head: SettingsHead
    let list: SettingsList
    private let root: PlainView
    /// Groups whose rare settings are shown.
    var opened: Set<String> = []
    /// Lines that were changed stay where they are until another page is opened, also with their usual value.
    private(set) var kept: Set<String> = []
    private var undos: [[App.Edit]] = []
    /// The command that waits for a key.
    var recording: Recording?
    /// Why the last change was not made.
    private var refusal: String?

    init(_ app: App) {
        self.app = app
        root = PlainView(app.look.color(.panel))
        side = SettingsSide(app.look)
        head = SettingsHead(app.look)
        list = SettingsList(app.look)
        super.init()
        window.controller = self
        window.delegate = self
        window.contentView = root
        [side, head, list.scroll].forEach(root.addSubview)
        head.field.delegate = self
        head.onClear = { [weak self] in self?.search("") }
        root.onLayout = { [weak self] in self?.layout() }
        show()
        window.center()
    }

    /// Kalon's colours to choose from, also while others are worn.
    private lazy var otherKalon = app.readKalon()
    var kalon: Kalon? { app.kalon ?? otherKalon }
    var settings: Settings { app.settings }
    var query: String { head.field.stringValue.trimmingCharacters(in: .whitespaces) }

    private func layout() {
        let size = root.bounds.size, left = size.width < 720 ? SettingsSide.narrow : side.wide, top = head.height
        side.frame = CGRect(x: 0, y: 0, width: left, height: size.height)
        head.frame = CGRect(x: left, y: 0, width: size.width - left, height: top)
        list.scroll.frame = CGRect(x: left, y: top, width: size.width - left, height: max(0, size.height - top))
        list.relayout()
    }

    /// Everything anew, after a change of the settings, the colours or the page.
    func show() {
        let look = app.look
        root.color = look.color(.panel)
        window.appearance = look.appearance
        window.backgroundColor = look.palette[.panel].nsColor
        let isSearching = !query.isEmpty
        head.show(look, isSearching ? "Search" : pages[page].title, isSearching ? "Results from all pages." : pages[page].about)
        side.look = look
        side.pages = pages.enumerated().map { i, page in .init(title: page.title, symbol: page.symbol, isOn: i == self.page && !isSearching, action: { [weak self] in self?.open(i) }) }
        side.below = [.init(title: "Undo", symbol: "arrow.uturn.backward", isOn: false, isEnabled: !undos.isEmpty, action: { [weak self] in self?.undo() }),
                      .init(title: "Settings File", symbol: "doc.text", isOn: false, action: { [weak self] in self?.app.openSettingsFile() })]
        if list.look !== look { list.look = look }
        list.cards = trouble + (isSearching ? found : cards(of: page))
        layout()
    }

    func open(_ page: Int) {
        guard pages.indices.contains(page) else { return }
        list.finishEditing()
        recording = nil
        (self.page, kept, opened, refusal) = (page, [], [], nil)
        head.field.stringValue = ""
        window.makeFirstResponder(nil)
        list.leaveFocus()
        show()
        list.scroll(.zero)
    }

    func windowWillClose(_ notification: Notification) {
        list.finishEditing()
        // The two hold each other.
        list.scroll.documentView = nil
        app.settingsClosed()
    }

    // MARK: Changing

    /// Writes the changes. What was wrong is said at the top of the page, and returned.
    @discardableResult func change(_ edits: [App.Edit]) -> String? {
        edits.forEach { kept.insert($0.section + "." + $0.name) }
        do throws(App.Refusal) {
            let back = try app.set(edits)
            if back != edits { undos.append(back) }
            refusal = nil
        } catch { refusal = app.isConfigWrong ? nil : error.why }
        show()
        return refusal ?? (app.isConfigWrong ? "The settings file has a mistake." : nil)
    }
    func change(_ row: SettingRow, to value: String?) { change([.init(section: row.section, name: row.name, value: value)]) }

    func undo() {
        guard let last = undos.popLast() else { return }
        do throws(App.Refusal) {
            _ = try app.set(last)
            refusal = nil
        } catch { refusal = app.isConfigWrong ? nil : error.why }
        show()
    }

    /// Said above everything else.
    private var trouble: [SettingsList.Card] {
        guard let why = app.isConfigWrong ? app.warning.map({ "Mistake in \($0). Settings can be changed here once it is fixed." }) : refusal else { return [] }
        return [.init(lines: [.init(id: "trouble", title: "", help: why, isWarning: true, parts: [
            .init(kind: .button("Open Settings File"), name: "Open Settings File", act: { [weak self] _ in self?.app.openSettingsFile() }),
        ])])]
    }

    // MARK: Pages

    func cards(of page: Int) -> [SettingsList.Card] {
        pages[page].groups.map { card($0, pages[page]) } + (pages[page].id == "keyboard" ? commands(NameTest(words: ""), isFound: false) : pages[page].id == "colors" ? [singleColours] : [])
    }

    private func isKept(_ item: SettingsPage.Item) -> Bool { !item.isRare || !item.row.isUsual(settings) || kept.contains(item.row.key) }
    private func card(_ group: SettingsPage.Group, _ page: SettingsPage) -> SettingsList.Card {
        let id = page.id + "/" + group.title, first = group.items.filter(isKept), count = group.items.count - first.count, isOpen = opened.contains(id)
        // A button for a single one would take as much room as the setting itself.
        var lines = (isOpen || count == 1 ? group.items : first).map(line)
        if count > 1 {
            lines.append(more(id, isOpen ? "Show Less" : "Show \(count) More"))
        }
        return .init(title: group.title, lines: lines)
    }
    /// Opens and closes a group.
    func more(_ id: String, _ title: String) -> SettingsList.Line {
        .init(id: id, title: "", parts: [.init(kind: .more(title, isOpen: opened.contains(id)), name: title, act: { [weak self] _ in
            self?.opened.formSymmetricDifference([id])
            self?.show()
        })])
    }

    /// All groups with something that fits.
    private var found: [SettingsList.Card] {
        let test = NameTest(words: query)
        var cards: [SettingsList.Card] = []
        for (i, page) in pages.enumerated() {
            for group in page.groups {
                let items = group.items.filter { test.accepts([page.title, page.former, group.title, group.former, $0.title, $0.former, $0.help, $0.words, $0.row.name].joined(separator: " ")) }
                if !items.isEmpty { cards.append(.init(title: page.title + (group.title.isEmpty ? "" : "  ·  " + group.title), open: { [weak self] in self?.open(i, group) }, lines: items.map(line))) }
            }
        }
        if let colours = singleColours(test) { cards.append(colours) }
        // On the page with the keys one looks for a command first.
        let commands = commands(test, isFound: true)
        cards = pages[page].id == "keyboard" ? commands + cards : cards + commands
        return cards.isEmpty ? [.init(lines: [.init(id: "nothing", title: "No matching settings or commands")])] : cards
    }
    private func open(_ page: Int, _ group: SettingsPage.Group) {
        open(page)
        opened.insert(pages[page].id + "/" + group.title)
        show()
        list.focus(on: group.items[0].row.key)
        list.leaveFocus()
    }

    func search(_ text: String) {
        recording = nil
        head.field.stringValue = text
        refusal = nil
        show()
        list.scroll(.zero)
    }
    func controlTextDidChange(_ notification: Notification) { search(head.field.stringValue) }
    func controlTextDidBeginEditing(_ notification: Notification) { head.needsDisplay = true }
    func controlTextDidEndEditing(_ notification: Notification) { head.needsDisplay = true }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.cancelOperation(_:)): escape()
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertNewline(_:)):
            window.makeFirstResponder(nil)
            head.needsDisplay = true
            list.leaveFocus()
            list.move(line: 1)
        default: return false
        }
        return true
    }
    private func goToSearch() {
        list.finishEditing()
        list.leaveFocus()
        head.field.takeKeys(app.look)
        head.needsDisplay = true
    }

    // MARK: Keys

    private var isTyping: Bool { list.isEditing || head.field.currentEditor() != nil }

    /// true if the key was used.
    func handle(_ event: NSEvent) -> Bool {
        let chords = KeyChord.possible(event)
        if recording != nil { record(chords); return true }
        guard let chord = chords.first else { return false }
        if !chord.modifiers.isDisjoint(with: [.command, .control]) { return handleCommand(chords) }
        if isTyping { return false }
        switch chord.key {
        case "down",
             "j" where !isNormal: list.move(line: 1)
        case "up",
             "k" where !isNormal: if !list.move(line: -1) { goToSearch() }
        case "tab": if !list.move(line: chord.modifiers.contains(.shift) ? -1 : 1) { goToSearch() }
        case "pagedown", "end": list.move(line: chord.key == "end" ? 10_000 : 8)
        case "pageup", "home": list.move(line: chord.key == "home" ? -10_000 : -8)
        case "left",
             "h" where !isNormal: list.move(part: -1)
        case "right",
             "l" where !isNormal: list.move(part: 1)
        case "return", "space": list.pressFocus()
        case "backspace", "forwarddelete": list.removeFocus()
        case "escape": escape()
        case "/" where !isNormal: goToSearch()
        // Letters look for something, as in the list of files.
        default:
            guard isNormal, chord.key.count == 1 else { return true }
            goToSearch()
            return false
        }
        return true
    }
    private var isNormal: Bool { settings.keyStyle == .normal }

    private func handleCommand(_ chords: [KeyChord]) -> Bool {
        if let number = chords.lazy.compactMap({ $0.modifiers == .command ? Int($0.key) : nil }).first, pages.indices.contains(number - 1) { open(number - 1); return true }
        if chords.contains(where: { $0.key == "tab" && $0.modifiers.contains(.control) }) {
            open((page + (chords[0].modifiers.contains(.shift) ? pages.count - 1 : 1)) % pages.count)
            return true
        }
        guard let command = chords.lazy.compactMap({ self.app.keyMap.command(for: [$0]) }).first else { return false }
        // These belong to the text that is being written; macOS finds the field.
        if isTyping, command.yieldsToText { return false }
        run(command)
        return true
    }

    /// Commands about files do nothing here.
    func run(_ command: Command) {
        switch command {
        case .close_tab, .close_window: window.close()
        case .undo: undo()
        case .filter, .search: goToSearch()
        case .quit: app.outside.quit()
        case .open_settings_file: app.openSettingsFile()
        case .about, .show_keys, .command_palette, .new_window:
            app.windows.last.map { if app.outside.showsWindows { $0.window.makeKeyAndOrderFront(nil) }; $0.run(command) }
        default: break
        }
    }

    /// First the search ends, then the frame around a line goes, then the window.
    private func escape() {
        if !head.field.stringValue.isEmpty { search(""); window.makeFirstResponder(nil) } else if head.field.currentEditor() != nil { window.makeFirstResponder(nil) } else if list.focus != nil { list.leaveFocus() } else { window.close() }
    }
}
