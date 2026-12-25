import AppKit
import BrowserCore
import UniformTypeIdentifiers

/// A line of a menu that does something of ours.
@MainActor final class MenuLine: NSMenuItem, NSMenuItemValidation {
    private let run: () -> Void
    private(set) var command: Command?
    /// The keys that do the same, the one people should learn first. A menu of ours shows it in words; the one at the top of the screen shows `keyEquivalent` with the signs of macOS.
    var keys: [KeySequence] = []
    private let mayRun: Bool
    init(_ title: String, isOn: Bool = false, isEnabled: Bool = true, _ run: @escaping () -> Void) {
        (self.run, mayRun) = (run, isEnabled)
        super.init(title: title, action: #selector(pressed), keyEquivalent: "")
        target = self
        state = isOn ? .on : .off
        self.isEnabled = isEnabled
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func pressed() { run() }
    /// Asked in the Edit menu, where macOS does the switching.
    func validateMenuItem(_ item: NSMenuItem) -> Bool { mayRun }

    /// A command with its key beside it. The key itself is caught earlier, by the window.
    convenience init(_ command: Command, _ app: App, title: String? = nil, isOn: Bool = false, isEnabled: Bool = true, run: (() -> Void)? = nil) {
        self.init(title ?? command.title, isOn: isOn, isEnabled: isEnabled && !app.settings.isOff(command)) { [weak app] in if let run { run() } else { app?.run(command) } }
        self.command = command
        keys = app.keyMap.keys(for: command)
        if let key = keys.first(where: { $0.count == 1 && $0[0].modifiers.contains(.command) })?[0].menuKey {
            keyEquivalent = key.key
            keyEquivalentModifierMask = key.modifiers
        }
    }
}

@MainActor extension NSMenuItem {
    /// The keys that do the same: ours, or the one macOS gave to a service.
    var shortcuts: [KeySequence] { (self as? MenuLine)?.keys ?? KeyChord(of: self).map { [[$0]] } ?? [] }
    var shortcut: String? { shortcuts.first?.spelled }
}

extension NSMenu {
    /// nil is a line between two groups. Commands that aren't built yet are left out, and with them the lines and menus that would have nothing to hold.
    /// An empty menu with a delegate stays: it is filled when it is opened.
    @MainActor static func make(_ title: String = "", _ items: [NSMenuItem?]) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        var isNewGroup = false
        for item in items {
            guard let item else { isNewGroup = menu.numberOfItems > 0; continue }
            if (item as? MenuLine)?.command?.isBuilt == false || item.submenu.map({ $0.numberOfItems == 0 && $0.delegate == nil }) == true { continue }
            if isNewGroup { menu.addItem(.separator()); isNewGroup = false }
            menu.addItem(item)
        }
        return menu
    }
    @MainActor static func line(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

extension App: NSMenuDelegate {
    /// Stands above the commands that can't be used yet.
    var whyOff: [NSMenuItem?] { settings.fileChanges ? [] : [NSMenuItem.sectionHeader(title: Settings.whyOff)] }

    /// The menu at the top of the screen. A test looks whether every command is in it.
    func makeMainMenu() -> NSMenu {
        func all(_ commands: Command?...) -> [NSMenuItem?] { commands.map { $0.map { MenuLine($0, self) } } }
        func system(_ title: String, _ action: Selector, _ key: String, _ flags: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = flags
            return item
        }
        let services = NSMenu(title: "Services")
        NSApp.servicesMenu = services
        let program = NSMenu.make(Product.name, all(.about, nil, .open_settings, .open_settings_file) + [
            nil, NSMenu.line("Services", services), nil, system("Hide \(Product.name)", #selector(NSApplication.hide(_:)), "h"),
            system("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            system("Show All", #selector(NSApplication.unhideAllApplications(_:)), "")] + all(nil, .quit))
        let file = NSMenu.make("File", all(.new_window, .new_tab, .reopen_tab, nil, .open, .open_in_tab, .open_in_background_tab, .open_in_window, .open_on_other_side, .open_with, .look_inside, .show_original, .show_in_finder, .open_terminal, nil,
                                           .show_info, .quick_preview, .share, .pin_folder, nil) + whyOff
                                + all(.new_folder, .folder_with_selection, .new_file, .rename, .rename_many, .duplicate, .make_alias, .make_link, .edit_tags)
                                + [NSMenu.line("Archives", .make("Archives", all(.compress, .compress_as, nil, .extract, .extract_to)))]
                                + all(nil, .trash, .put_back, .delete_for_good, .empty_trash, nil, .pause_change, .stop_change, nil, .close_tab, .close_window))
        // The first ones belong to the text field that is in use; macOS finds it.
        let edit = NSMenu.make("Edit", [system("Undo", Selector(("undo:")), "z"), system("Redo", Selector(("redo:")), "z", [.command, .shift]), nil,
                                        system("Cut", #selector(NSText.cut(_:)), "x"), system("Copy", #selector(NSText.copy(_:)), "c"), system("Paste", #selector(NSText.paste(_:)), "v"), nil] + whyOff
                                + all(.move_here, .copy_to_other, .move_to_other, nil, .copy_path, .copy_name, nil) + [system("Select All", #selector(NSText.selectAll(_:)), "a")]
                                + all(.invert_selection, .select_pattern, nil, .filter, .search))
        edit.autoenablesItems = true
        let view = NSMenu.make("View", all(.view_list, .view_columns, .view_grid, nil) + [sortMenu(), groupMenu()]
                                + all(.forget_view, nil, .toggle_sidebar, .toggle_preview, .two_panes, .toggle_hidden, nil, .unfold, .fold, .folder_sizes, .refresh, nil, .bigger, .smaller, .usual_zoom, nil, .full_screen))
        for menu in [view] + view.items.compactMap(\.submenu) { menu.delegate = self }
        let go = NSMenu.make("Go", all(.back, .forward, .parent_folder, nil, .go_home, .go_desktop, .go_documents, .go_downloads, .go_applications, .go_root, .go_trash, nil,
                                       .recent_places, .recent_files, .edit_path, nil, .connect_server, .eject))
        let window = NSMenu.make("Window", [system("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), system("Zoom", #selector(NSWindow.performZoom(_:)), "")]
                                + all(nil, .next_tab, .previous_tab, .tab_to_window))
        let help = NSMenu.make("Help", all(.command_palette, .show_keys))
        NSApp.windowsMenu = window
        NSApp.helpMenu = help
        return .make("", [program, file, edit, view, go, window, help].map { NSMenu.line($0.title, $0) })
    }
    fileprivate func sortMenu() -> NSMenuItem { choices("Sort By", without: "Sort by ", [.sort_name, .sort_kind, .sort_size, .sort_changed, .sort_created, .sort_added, nil, .reverse_sort]) }
    fileprivate func groupMenu() -> NSMenuItem { choices("Group By", without: "Group by ", [.group_none, .group_kind, .group_changed, .group_size]) }
    fileprivate func viewMenu() -> NSMenuItem { choices("View", without: "View ", [.view_list, .view_columns, .view_grid]) }
    /// Those in use have a mark. What the menu's own title says is not said again in each line.
    private func choices(_ title: String, without said: String, _ commands: [Command?]) -> NSMenuItem {
        NSMenu.line(title, .make(title, commands.map { $0.map { MenuLine($0, self, title: $0.title.replacingOccurrences(of: said, with: ""), isOn: frontWindow?.isOn($0) == true) } }))
    }
    func menuNeedsUpdate(_ menu: NSMenu) { for case let line as MenuLine in menu.items { line.state = line.command.flatMap { frontWindow?.isOn($0) } == true ? .on : .off } }
}

/// What other programs offer for the selected files. Only macOS knows that, so it is asked when the menu is opened.
@MainActor final class ServicesMenu: NSMenu, NSMenuDelegate {
    private let outside: Outside
    init(_ outside: Outside) {
        self.outside = outside
        super.init(title: "Services")
        delegate = self
    }
    required init(coder: NSCoder) { fatalError() }
    func menuNeedsUpdate(_ menu: NSMenu) { if items.isEmpty { outside.fill(self) } }
}

extension NSMenu {
    /// For the text that is being written in a field.
    @MainActor static func ofText(_ text: NSText, isSecret: Bool) -> NSMenu {
        func line(_ title: String, _ key: String, isEnabled: Bool = true, _ run: @escaping (NSText) -> Void) -> NSMenuItem {
            let line = MenuLine(title, isEnabled: isEnabled) { [weak text] in text.map(run) }
            line.keys = [KeySequence(keys: key)!]
            return line
        }
        let canCopy = text.selectedRange.length > 0 && !isSecret
        return .make("", [line("Cut", "cmd+x", isEnabled: canCopy) { $0.cut(nil) }, line("Copy", "cmd+c", isEnabled: canCopy) { $0.copy(nil) }, line("Paste", "cmd+v") { $0.paste(nil) }, nil,
                          line("Select All", "cmd+a") { $0.selectAll(nil) }])
    }
}

extension App {
    /// Shows any menu but the one at the top of the screen: below a button or the pointer, in the look of the program.
    /// `isPressed`: the button that opened it is still down, and an entry can be chosen by letting it go there.
    func popUp(_ menu: NSMenu, around rect: NSRect, in view: NSView, isPressed: Bool = false) {
        guard let window = view.window else { return }
        popUpMenu?.close()
        let new = PopUpMenu(menu, look, outside, around: window.convertToScreen(view.convert(rect, to: nil)), over: window, isPressed: isPressed)
        new.onClose = { [weak self] in self?.popUpMenu = nil }
        popUpMenu = new
    }

    /// The right button, or the left one with Ctrl. true if there was a menu at that place. Without this macOS would show it in its own look.
    func opensMenu(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard event.asksForMenu else { return false }
        var place = window.contentView?.superview?.hitTest(event.locationInWindow)
        while let view = place {
            if let field = view as? NSTextField, field.isEditable, field.currentEditor() == nil { window.makeFirstResponder(field) }
            let text = view as? NSText ?? (view as? NSTextField)?.currentEditor()
            (text as? NSTextView)?.selectWord(at: event)
            if let menu = text.map({ NSMenu.ofText($0, isSecret: $0.delegate is NSSecureTextField) }) ?? view.menu(for: event) {
                popUp(menu, around: NSRect(origin: view.convert(event.locationInWindow, from: nil), size: .zero), in: view, isPressed: true)
                return true
            }
            place = view.superview
        }
        return false
    }
}

extension NSEvent {
    /// The right button, or the left one with Ctrl.
    var asksForMenu: Bool { type == .rightMouseDown || type == .leftMouseDown && modifierFlags.contains(.control) }
}

extension NSTextView {
    /// As in every text of macOS, its menu is for the word under the pointer, unless that is part of what is selected.
    fileprivate func selectWord(at event: NSEvent) {
        guard let window else { return }
        // The letter under the pointer; behind the text there is none, only the place to paste.
        let i = characterIndex(for: window.convertPoint(toScreen: event.locationInWindow)), length = (string as NSString).length
        guard i < length else { return setSelectedRange(NSRange(location: length, length: 0)) }
        if !NSLocationInRange(i, selectedRange()) { setSelectedRange(selectionRange(forProposedRange: NSRange(location: i, length: 0), granularity: .selectByWord)) }
    }
}

extension BrowserController {
    /// For the commands that choose or switch something: whether it is so now.
    func isOn(_ command: Command) -> Bool {
        let sort = pane.shown.sort
        switch command {
        case .view_list: return pane.view == .list
        case .view_columns: return pane.view == .columns
        case .view_grid: return pane.view == .grid
        case .sort_name: return sort.key == .name
        case .sort_kind: return sort.key == .kind
        case .sort_size: return sort.key == .size
        case .sort_changed: return sort.key == .changed
        case .sort_created: return sort.key == .created
        case .sort_added: return sort.key == .added
        case .reverse_sort: return sort.reversed
        case .group_none: return pane.grouping == .none
        case .group_kind: return pane.grouping == .kind
        case .group_changed: return pane.grouping == .changed
        case .group_size: return pane.grouping == .size
        case .toggle_hidden: return pane.model.showHidden
        case .toggle_sidebar: return showsSidebar
        case .toggle_preview: return showsPreview
        case .two_panes: return pane.beside != nil
        default: return false
        }
    }
    private var isInTrash: Bool { Paths.isInside(pane.folder, app.surroundings.home + "/.Trash") || pane.folder.contains("/.Trashes/") }

    /// For the selected items.
    func menuForRows() -> NSMenu {
        let paths = pane.chosenPaths, shown = pane.shown, rows = shown.chosenRows
        guard !paths.isEmpty else { return menuForFolder() }
        /// It belongs to the items it was opened for, also when the folder changes while it is open.
        func line(_ c: Command, _ title: String? = nil) -> NSMenuItem {
            MenuLine(c, app, title: title) { [weak self] in self?.ifStillChosen(paths) { self?.run(c) } }
        }
        func all(_ commands: Command?...) -> [NSMenuItem?] { commands.map { $0.map { line($0) } } }
        let looking = all(.show_info, .quick_preview)
        if isInTrash { return .make("", app.whyOff + all(.put_back, .delete_for_good, nil) + looking + all(.copy_files, .copy_path) + [services()] + all(nil, .empty_trash)) }

        if pane.archive != nil {
            let isFolder = rows.count == 1 && shown.entry(rows[0]).opensAsFolder
            return .make("", app.whyOff + (isFolder ? all(.open, .open_in_tab, nil) : []) + all(.extract, .extract_to, nil, .copy_path, .copy_name))
        }

        let one = rows.count == 1 ? shown.entry(rows[0]) : nil, isFolder = one?.opensAsFolder == true, isPackage = one?.flags.contains(.package) == true
        let areArchives = rows.allSatisfy { shown.kind($0).family == .archive }
        var items = all(.open)
        if isFolder { items += all(.open_in_tab, .open_in_window) + (pane.beside == nil ? [] : all(.open_on_other_side)) } else { items.append(NSMenu.line("Open With", openWithMenu())) }
        if isPackage || areArchives && one != nil { items.append(line(.look_inside, areArchives ? "Show Archive Contents" : nil)) }
        if one?.flags.contains(.link) == true { items.append(line(.show_original)) }
        if pane.found != nil, one != nil, let folder = Paths.parent(paths[0]) { items.append(MenuLine("Show in Enclosing Folder") { [weak self] in self?.go(folder, item: Paths.name(paths[0])) }) }
        items += [nil] + app.whyOff + all(.trash, .delete_for_good, nil) + looking + all(one == nil ? .rename_many : .rename, .duplicate, .make_alias) + (one == nil ? all(.folder_with_selection) : [])
        items += all(nil, .compress, .compress_as) + (areArchives ? all(.extract, .extract_to) : [])
        items += [nil, line(.cut_files, "Cut"), line(.copy_files), line(.paste), line(.copy_path, one == nil ? "Copy Paths" : nil)] + all(nil, .edit_tags, .share) + [services()]
        let more = [line(.copy_name, one == nil ? "Copy Names" : nil)] + all(.show_in_finder) + (isFolder ? [line(.pin_folder, isPinned(paths[0]) ? "Unpin from Sidebar" : "Pin to Sidebar")] : []) + all(nil, .make_link, .copy_to_other, .move_to_other) + ownLines(for: paths)
        return .make("", items + [nil, NSMenu.line("More", .make("", more))])
    }

    private func services() -> NSMenuItem { NSMenu.line("Services", ServicesMenu(app.outside)) }

    /// The user's own commands, for the items the menu was opened for.
    private func ownLines(for paths: [String]) -> [NSMenuItem?] {
        [nil] + app.ownCommands.map { c in
            let line = MenuLine(c.name) { [weak self] in
                if paths.isEmpty { self?.run(c) } else { self?.ifStillChosen(paths) { self?.run(c) } }
            }
            line.keys = c.key.map { [[$0]] } ?? []
            return line
        }
    }

    /// For the folder itself.
    func menuForFolder() -> NSMenu {
        func all(_ commands: Command?...) -> [NSMenuItem?] { commands.map { $0.map { MenuLine($0, app, isOn: isOn($0)) } } }
        if pane.archive != nil {
            return .make("", app.whyOff + all(.extract, .extract_to) + [nil, app.viewMenu(), app.sortMenu(), app.groupMenu()] + all(.toggle_hidden, nil, .select_all))
        }
        let changes = isInTrash ? all(.empty_trash) : all(.new_folder, .new_file, .paste, .move_here)
        return .make("", app.whyOff + changes + [nil, app.viewMenu(), app.sortMenu(), app.groupMenu()] + (app.hasOwnView(pane.folder) ? all(.forget_view) : []) + all(.toggle_hidden, .folder_sizes, nil) + [
            MenuLine(.open_terminal, app), MenuLine("Copy Folder Path") { [weak self] in self.map { $0.copy([$0.pane.folder], "path") } },
            MenuLine(isPinned(pane.folder) ? "Unpin Folder from Sidebar" : "Pin Folder to Sidebar") { [weak self] in self.map { $0.togglePin($0.pane.folder) } },
            MenuLine(.show_info, app, title: "Get Folder Info") { [weak self] in self.map { $0.showInfo(ofFolder: $0.pane.folder, $0.pane.title) } }] + all(nil, .select_all, .refresh)
            + (app.ownCommands.isEmpty ? [] : [NSMenu.line("More", .make("", ownLines(for: [])))]))
    }

    /// The programs that can open the selected files, the usual one first.
    func openWithMenu() -> NSMenu {
        guard pane.shown.selectedCount > 0 else { return .make("", [MenuLine("No Items Selected", isEnabled: false) {}]) }
        let (programs, usual) = fittingPrograms(), paths = pane.chosenPaths
        func lines(isMarked: Bool, _ run: @escaping (URL) -> Void) -> [NSMenuItem?] {
            guard !programs.isEmpty else { return [MenuLine("No Apps Available", isEnabled: false) {}] }
            return programs.map { program in
                let line = MenuLine(Paths.name(program.deletingPathExtension().path), isOn: isMarked && program == usual) { [weak self] in self?.ifStillChosen(paths) { run(program) } }
                let icon = NSWorkspace.shared.icon(forFile: program.path)
                icon.size = NSSize(width: 16, height: 16)
                line.image = icon
                return line
            }
        }
        var items = lines(isMarked: false) { [weak self] in self?.openChosen(with: $0) }
        if programs.count > 1, usual != nil { items.insert(nil, at: 1) }
        items += [nil, MenuLine("Other…") { [weak self] in self?.ifStillChosen(paths) { self?.chooseProgram(always: false) } }]
        if let kind = chosenKind {
            let always = lines(isMarked: true) { [weak self] in self?.openAlways(kind, with: $0) } + [nil, MenuLine("Other…") { [weak self] in self?.ifStillChosen(paths) { self?.chooseProgram(always: true) } }]
            items.append(NSMenu.line("Always Open “.\(kind.ending)” With", .make("", always)))
        }
        return .make("", items)
    }

    func menu(for row: SidebarView.Row) -> NSMenu? {
        guard row.isFolder else { return nil }
        let path = row.place.path
        var items: [NSMenuItem?] = [MenuLine("Open") { [weak self] in self?.go(path) }, MenuLine("Open in New Tab") { [weak self] in self?.openTab(path) },
                                    MenuLine("Open in New Window") { [weak app] in app?.openWindow([path]) }, nil,
                                    MenuLine(.show_in_finder, app) { [weak app] in app?.outside.reveal([path]) }, MenuLine(.copy_path, app) { [weak self] in self?.copy([path], "path") },
                                    MenuLine(.show_info, app) { [weak self] in self?.showInfo(ofFolder: path, row.place.title) }]
        if path == app.surroundings.home + "/.Trash" { items += [nil, MenuLine(.empty_trash, app)] }
        if row.section == .pins { items += [nil, MenuLine("Unpin from Sidebar") { [weak self] in self?.togglePin(path) }] }
        if row.disk?.canEject == true { items += [nil, MenuLine("Eject") { [weak self] in self?.eject(path, row.place.title) }] }
        return .make("", items)
    }

    private func isPinned(_ path: String) -> Bool { app.pins.places(home: app.surroundings.home).contains { $0.path == path } }
}
