import AppKit
import BrowserCore
import UniformTypeIdentifiers

/// A line of a menu that does something of ours.
@MainActor final class MenuLine: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, isOn: Bool = false, isEnabled: Bool = true, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(pressed), keyEquivalent: "")
        target = self
        state = isOn ? .on : .off
        self.isEnabled = isEnabled
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func pressed() { run() }

    /// A command with its key beside it. The key itself is caught earlier, by the window.
    convenience init(_ command: Command, _ app: App, title: String? = nil, isOn: Bool = false, isEnabled: Bool = true, run: (() -> Void)? = nil) {
        self.init(title ?? command.title, isOn: isOn, isEnabled: isEnabled && !app.settings.isOff(command)) { [weak app] in if let run { run() } else { app?.run(command) } }
        if let key = app.keyMap.keys(for: command).first(where: { $0.count == 1 && $0[0].modifiers.contains(.command) })?[0].menuKey {
            keyEquivalent = key.key
            keyEquivalentModifierMask = key.modifiers
        }
    }
}

extension NSMenu {
    @MainActor static func make(_ title: String = "", _ items: [NSMenuItem?]) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        for item in items { menu.addItem(item ?? .separator()) }
        return menu
    }
    @MainActor static func line(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

extension App {
    /// Stands above the commands that can't be used yet.
    var whyOff: [NSMenuItem?] { settings.fileChanges ? [] : [NSMenuItem.sectionHeader(title: Settings.whyOff)] }

    /// The menu at the top of the screen, made from the list of commands.
    func makeMainMenu() -> NSMenu {
        func command(_ c: Command) -> NSMenuItem { MenuLine(c, self) }
        func system(_ title: String, _ action: Selector, _ key: String, _ flags: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = flags
            return item
        }
        func all(_ group: Command.Group) -> [NSMenuItem?] { Command.all.filter { $0.info.group == group }.map(command) }

        let program = NSMenu.make(Product.name, [
            command(.about), nil, command(.open_settings), nil,
            system("Hide \(Product.name)", #selector(NSApplication.hide(_:)), "h"),
            system("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            system("Show All", #selector(NSApplication.unhideAllApplications(_:)), ""), nil, command(.quit),
        ])
        let changes: [NSMenuItem?] = [nil] + whyOff + [command(.new_folder), command(.new_file), command(.rename), command(.duplicate), command(.folder_with_selection), command(.make_alias), command(.make_link), command(.move_here), command(.trash), command(.delete_for_good)]
        let file = NSMenu.make("File", [command(.new_window), command(.new_tab), command(.reopen_tab), nil, command(.open), command(.open_in_tab), command(.open_in_window), command(.open_with),
                                        command(.look_inside), command(.quick_preview), nil, command(.copy_path), command(.copy_name), command(.show_in_finder), command(.open_terminal), command(.pin_folder)]
                                        + changes + [nil, command(.close_tab), command(.close_window)])
        // These belong to the text field that is in use; macOS finds it.
        let edit = NSMenu.make("Edit", [system("Undo", Selector(("undo:")), "z"), system("Redo", Selector(("redo:")), "z", [.command, .shift]), nil,
                                        system("Cut", #selector(NSText.cut(_:)), "x"), system("Copy", #selector(NSText.copy(_:)), "c"), system("Paste", #selector(NSText.paste(_:)), "v"),
                                        system("Select All", #selector(NSText.selectAll(_:)), "a"), nil, command(.invert_selection), command(.select_pattern), nil, command(.filter), command(.search)])
        edit.autoenablesItems = true
        let view = NSMenu.make("View", all(.looking) + [nil, NSMenu.line("Sort", .make("Sort", all(.sorting))), command(.refresh)])
        let go = NSMenu.make("Go", all(.going).filter { $0?.title != Command.refresh.title } + [command(.parent_folder)])
        let window = NSMenu.make("Window", [system("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), system("Zoom", #selector(NSWindow.performZoom(_:)), ""), nil,
                                            command(.next_tab), command(.previous_tab)])
        let help = NSMenu.make("Help", [command(.command_palette), command(.show_keys)])
        NSApp.windowsMenu = window
        NSApp.helpMenu = help
        return .make("", [program, file, edit, view, go, window, help].map { NSMenu.line($0.title, $0) })
    }
}

extension BrowserController {
    /// For the selected items.
    func menuForRows() -> NSMenu {
        let paths = pane.chosenPaths, shown = pane.shown, rows = shown.selectedRows
        guard !paths.isEmpty else { return menuForFolder() }
        let isFolder = rows.count == 1 && shown.entry(rows[0]).opensAsFolder, isPackage = rows.count == 1 && shown.entry(rows[0]).flags.contains(.package)
        /// It belongs to the items it was opened for, also when the folder changes while it is open.
        func line(_ c: Command, _ title: String? = nil) -> NSMenuItem {
            MenuLine(c, app, title: title) { [weak self] in
                guard let self else { return }
                if pane.chosenPaths == paths { run(c) } else { say("This folder has just changed, so nothing was done") }
            }
        }
        var items: [NSMenuItem?] = [line(.open)]
        if isFolder { items += [line(.open_in_tab), line(.open_in_window)] } else { items.append(NSMenu.line("Open With", openWithMenu())) }
        if isPackage { items.append(line(.look_inside, "Look Inside")) }
        items += [nil, line(.quick_preview), nil, line(.copy_files)] + app.whyOff + [line(.cut_files, "Cut"), line(.duplicate), line(.rename), line(.folder_with_selection), line(.make_alias), line(.trash), line(.delete_for_good), nil, line(.copy_path, rows.count > 1 ? "Copy the Paths" : nil), line(.copy_name, rows.count > 1 ? "Copy the Names" : nil), line(.show_in_finder)]
        if pane.found != nil, rows.count == 1, let folder = Paths.parent(paths[0]) { items.append(MenuLine("Go to its Folder") { [weak self] in self?.go(folder, item: Paths.name(paths[0])) }) }
        if isFolder { items += [nil, line(.pin_folder, isPinned(paths[0]) ? "Unpin" : "Pin")] }
        return .make("", items)
    }

    /// For the folder itself.
    func menuForFolder() -> NSMenu {
        let sort = pane.shown.sort
        func order(_ c: Command, _ key: Sort.Key) -> NSMenuItem { MenuLine(c, app, isOn: sort.key == key) }
        let orders = NSMenu.make("", [order(.sort_name, .name), order(.sort_kind, .kind), order(.sort_size, .size), order(.sort_changed, .changed), order(.sort_created, .created),
                                      order(.sort_added, .added), nil, MenuLine(.reverse_sort, app, isOn: sort.reversed)])
        return .make("", [MenuLine(.view_list, app, isOn: pane.view == .list), MenuLine(.view_columns, app, isOn: pane.view == .columns), NSMenu.line("Sort", orders),
                          MenuLine(.toggle_hidden, app, isOn: pane.model.showHidden), nil] + app.whyOff + [MenuLine(.new_folder, app), MenuLine(.new_file, app), MenuLine(.paste, app), nil, MenuLine(.select_all, app), MenuLine(.refresh, app), nil, MenuLine(.open_terminal, app),
                          MenuLine("Copy the Path of this Folder") { [weak self] in self.map { $0.copy([$0.pane.folder], "path") } },
                          MenuLine(isPinned(pane.folder) ? "Unpin this Folder" : "Pin this Folder") { [weak self] in self.map { $0.togglePin($0.pane.folder) } }])
    }

    /// The programs that can open the selected files, the usual one first.
    func openWithMenu() -> NSMenu {
        // Asked by the ending, so that a disk that doesn't answer can't hold up the menu.
        let shown = pane.shown, types = Array(Set(shown.selectedRows.prefix(2000).map { UTType(filenameExtension: shown.listing.fileExtension(Int(shown.rows[$0]))) ?? .plainText }))
        guard let first = types.first else { return .make("", [MenuLine("Nothing is selected", isEnabled: false) {}]) }
        let usual = types.count == 1 ? NSWorkspace.shared.urlForApplication(toOpen: first) : nil
        var programs = NSWorkspace.shared.urlsForApplications(toOpen: first)
        for type in types.dropFirst() { let others = Set(NSWorkspace.shared.urlsForApplications(toOpen: type)); programs.removeAll { !others.contains($0) } }
        programs.sort { ($0 == usual ? "" : $0.lastPathComponent.lowercased()) < ($1 == usual ? "" : $1.lastPathComponent.lowercased()) }
        guard !programs.isEmpty else { return .make("", [MenuLine("No program for this", isEnabled: false) {}]) }
        var items: [NSMenuItem?] = programs.map { program in
            let line = MenuLine(program.deletingPathExtension().lastPathComponent) { [weak self] in self?.openChosen(with: program) }
            let icon = NSWorkspace.shared.icon(forFile: program.path)
            icon.size = NSSize(width: 16, height: 16)
            line.image = icon
            return line
        }
        if programs.count > 1, programs[0] == usual { items.insert(nil, at: 1) }
        return .make("", items)
    }

    func menu(for row: SidebarView.Row) -> NSMenu? {
        guard row.isFolder else { return nil }
        let path = row.place.path
        var items: [NSMenuItem?] = [MenuLine("Open") { [weak self] in self?.go(path) }, MenuLine("Open in a New Tab") { [weak self] in self?.openTab(path) },
                                    MenuLine("Open in a New Window") { [weak app] in app?.openWindow([path]) }]
        if row.section == .pins { items += [nil, MenuLine("Unpin") { [weak self] in self?.togglePin(path) }] }
        if row.disk?.canEject == true { items += [nil, MenuLine("Eject") { [weak self] in self?.eject(row.place) }] }
        return .make("", items)
    }

    func eject(_ place: Place) {
        say("Ejecting “\(place.title)”…")
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: place.path)) }
            DispatchQueue.main.async { [weak self] in
                switch result {
                case .success: self?.say("“\(place.title)” can be taken out")
                case .failure: self?.say("“\(place.title)” is still in use and was not ejected")
                }
            }
        }
    }

    private func isPinned(_ path: String) -> Bool { app.pins.places(home: app.surroundings.home).contains { $0.path == path } }
}
