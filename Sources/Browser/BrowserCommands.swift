import AppKit
import BrowserCore
import FileWorker

/// What each command does in a window.
extension BrowserController {
    func run(_ command: Command) {
        let pane = pane, shown = pane.shown
        guard pane.archive == nil || isInSidebar || command.worksInArchive else { return sayTakeOut() }
        switch command {
        case .down: isInSidebar ? moveInSidebar(1) : moveLines(1)
        case .up: isInSidebar ? moveInSidebar(-1) : moveLines(-1)
        case .first: isInSidebar ? moveInSidebar(-1000) : moveTo(0)
        case .last: isInSidebar ? moveInSidebar(1000) : moveTo(shown.count - 1)
        case .half_page_down: moveLines(max(1, (active?.rowsOnScreen ?? 2) / 2))
        case .half_page_up: moveLines(-max(1, (active?.rowsOnScreen ?? 2) / 2))
        case .page_down: moveLines(max(1, (active?.rowsOnScreen ?? 2) - 1))
        case .page_up: moveLines(-max(1, (active?.rowsOnScreen ?? 2) - 1))
        case .open:
            if isInSidebar { return openSidebarRow() }
            openChosen()
            // The name was typed to get here; afterwards all files are there again.
            if isNormal, pane.finding?.kind == .filter, pane.shown.count > 0 { pane.stopFinding(); moved() }
        case .enter_folder:
            if stepSideways(1) { return }
            if isInSidebar { openSidebarRow() } else if let row = shown.cursor { enter(row) }
        case .unfold:
            guard !isInSidebar, let row = shown.cursor else { return }
            if pane.view != .list { say("Folders can only be expanded in List view") } else if !pane.canUnfold(row) { say("Only a folder can be expanded") } else { pane.unfold(row) }
        case .fold: if !isInSidebar, let row = shown.cursor, pane.view == .list { pane.fold(row) }
        case .look_inside: if let row = shown.cursor { enter(row, evenOthers: true) }
        case .parent_folder:
            guard !isInSidebar, !stepSideways(-1) else { return }
            keepScroll()
            pane.goUp(ready: pane.view == .columns ? Paths.parent(pane.folder).flatMap(columns.model) : nil)

        case .back: keepScroll(); pane.back()
        case .forward: keepScroll(); pane.forward()
        case .go_home: go(app.surroundings.home)
        case .go_desktop: go(app.surroundings.home + "/Desktop")
        case .go_documents: go(app.surroundings.home + "/Documents")
        case .go_downloads: go(app.surroundings.home + "/Downloads")
        case .go_root: go("/")
        case .edit_path:
            isInSidebar = false
            let path = Paths.short(pane.folder, home: app.surroundings.home)
            lastPath = path
            top.edit(.path, path.hasSuffix("/") ? path : path + "/")
        case .refresh: pane.refresh(asked: true); app.readDisks()

        // The same key once more changes between the folder and all below it.
        case .filter: beginFinding(top.editing == .find && top.content.findKind == .filter ? .search : .filter)
        case .search: beginFinding(top.editing == .find && top.content.findKind == .search ? .filter : .search)
        case .select_pattern: top.edit(.pattern, "")
        case .select_down: moveLines(1, extending: true)
        case .select_up: moveLines(-1, extending: true)
        case .toggle_selection: toggleHere()
        case .select_range:
            pane.moving = pane.moving == .range ? .plain : .range
            if pane.moving == .range { shown.setCursor(shown.cursor ?? 0) }
            showSelection()
        case .select_all: shown.selectAll(); showSelection()
        case .invert_selection: shown.invert(); showSelection()
        case .clear: clear()

        case .quick_preview: if !pane.chosenPaths.isEmpty, app.outside.showsWindows { quickLook.toggle(pane.chosenPaths) }
        case .toggle_preview:
            showsPreview.toggle()
            app.prefer { $0.preview = showsPreview }
            layout()
            showPreview()
            if showsPreview, !room.preview { say("The window is too narrow for the preview. \(app.keyMap.keys(for: .quick_preview).first?.spelled ?? "Quick Look") opens a large one") }
        case .toggle_sidebar:
            showsSidebar.toggle()
            app.prefer { $0.sidebar = showsSidebar }
            isInSidebar = false
            layout()
            if showsSidebar, !room.sidebar { say("The window is too narrow for the sidebar") }
        case .toggle_hidden:
            let show = !pane.model.showHidden
            columns.setShowHidden(show)
            pane.setShowHidden(show)
            app.prefer { $0.showHidden = show }
            if let c = pane.shown.cursor { active?.reveal(c) }
            say(show ? "Hidden files are shown" : "Hidden files are not shown")
        case .view_list: set(Settings.View.list)
        case .view_columns: set(Settings.View.columns)
        case .forget_view: forgetView()
        case .bigger, .smaller, .usual_zoom: arrange(command)
        case .full_screen: if app.outside.showsWindows { window.toggleFullScreen(nil) }
        case .sort_name: sort(by: .name)
        case .sort_kind: sort(by: .kind)
        case .sort_size: sort(by: .size)
        case .sort_changed: sort(by: .changed)
        case .sort_created: sort(by: .created)
        case .sort_added: sort(by: .added)
        case .reverse_sort: var s = shown.sort; s.reversed.toggle(); set(s)

        case .new_tab: openTab(pane.folder, inFront: true)
        case .close_tab: closeTab(front)
        case .reopen_tab: if panes.count >= 32 { say("The limit is 32 tabs") } else if let last = app.closedTabs.popLast() { openTab(last.folder, inFront: true, visit: last) }
        case .next_tab: selectTab((front + 1) % panes.count)
        case .previous_tab: selectTab((front + panes.count - 1) % panes.count)
        case .open_in_tab: folderHere().map { openTab($0) }
        case .open_in_background_tab: folderHere().map { openTab($0, inFront: !look.settings.newTabInFront) }
        case .tab_1, .tab_2, .tab_3, .tab_4, .tab_5, .tab_6, .tab_7, .tab_8: selectTab(Int(String(command.rawValue.last!))! - 1)
        case .last_tab: selectTab(panes.count - 1)
        case .new_window: app.openWindow([pane.folder])
        case .open_in_window: if let folder = folderHere() { app.openWindow([folder]) }
        case .close_window: if windowShouldClose(window) { window.close() }
        case .switch_area:
            if switchSide(backwards: isBackwards) { return }
            guard room.sidebar || isInSidebar else { return }
            isInSidebar.toggle()
            sidebar.cursor = isInSidebar ? sidebar.rows.firstIndex { $0.place.path == pane.folder } ?? 0 : nil
            showSelection()

        case .open_with: popUp(openWithMenu())
        case .show_menu: popUp(menuForRows())
        case .show_in_finder: app.outside.reveal(pane.chosenPaths.isEmpty ? [pane.folder] : pane.chosenPaths)
        case .open_terminal: app.outside.openTerminal(pane.folder, look.settings) { [weak self] in self?.say($0) }
        case .cut_files, .paste, .move_here, .duplicate, .rename, .new_folder, .new_file, .trash, .delete_for_good, .undo, .redo, .stop_change, .pause_change: change(command)
        case .copy_files:
            let paths = pane.chosenPaths
            guard !paths.isEmpty, !holdsHidden() else { return }
            changes.setCut(nil)
            app.outside.copyFiles(paths)
            say(paths.count == 1 ? "Copied “\(Paths.name(paths[0]))”" : "Copied \(Wording.grouped(paths.count)) items")
        case .copy_path: copy(pane.chosenPaths.isEmpty ? [pane.folder] : pane.chosenPaths, "path")
        case .copy_name: copy(pane.chosenPaths.map(Paths.name), "name")
        case .pin_folder: if let folder = folderHere() ?? (isInSidebar ? nil : pane.folder) { togglePin(folder) }
        case .compress, .compress_as, .extract, .extract_to: archive(command)
        case .rename_many, .folder_with_selection, .make_alias, .make_link, .put_back, .empty_trash, .go_trash: tidy(command)
        case .show_info, .share, .edit_tags, .folder_sizes, .connect_server, .eject, .go_applications: extra(command)
        case .view_grid, .group_none, .group_kind, .group_changed, .group_size, .two_panes, .copy_to_other, .move_to_other, .recent_places, .recent_files, .open_on_other_side: arrange(command)
        case .tab_to_window: giveOwnWindow(front)
        case .show_original: showOriginal()
        case .open_settings_file: app.openSettingsFile()
        case .command_palette: show(allCommands())
        case .show_keys: showKeys()
        case .open_settings: app.openSettings()
        case .about: showAbout()
        case .quit: app.outside.quit()
        }
    }

    func move(_ step: Int, extending: Bool = false) {
        guard let cursor = pane.shown.cursor else { pane.shown.move(step); return moved() }
        moveTo(cursor + step, extending: extending)
    }
    func moveTo(_ row: Int, extending: Bool = false) {
        if pane.moving == .marks, !extending { pane.shown.setCursorAlone(row) } else { pane.shown.setCursor(row, extending: extending || pane.moving == .range) }
        moved()
    }
    func moved() {
        showSelection()
        if let c = pane.shown.cursor { active?.reveal(c) }
    }
    private func toggleHere() {
        let shown = pane.shown
        guard let row = shown.cursor else { return }
        // The first time the row is already selected, because the cursor is on it; then it just stays selected.
        if pane.moving == .marks || !shown.isSelected(row) { shown.toggle(row) }
        pane.moving = .marks
        if shown.selectedCount == 0 { pane.moving = .plain; shown.setCursor(row) }
        moveTo(row + 1)
    }

    /// One thing at a time, the nearest first.
    func clear() {
        if quickLook.isOpen { quickLook.close() } else if pane.measuring != nil { run(.stop_change) } else if isInSidebar { leaveSidebar() } else if pane.moving == .range { pane.moving = .plain; showSelection() }
        else if pane.shown.selectedCount > 1 || pane.moving == .marks { pane.moving = .plain; pane.shown.setCursor(pane.shown.cursor); showSelection() }
        else if pane.finding != nil { pane.stopFinding(); top.stopEditing() }
        else if let c = pane.shown.cursor, !pane.shown.isSelected(c) { pane.shown.setCursor(c); showSelection() }
    }

    /// The folder under the cursor, for "open in a new tab".
    func folderHere() -> String? {
        if isInSidebar, let i = sidebar.cursor, sidebar.rows.indices.contains(i) { return sidebar.rows[i].isFolder ? sidebar.rows[i].place.path : nil }
        guard let row = pane.shown.cursor, opensHere(pane.shown, row) else { return nil }
        return pane.path(row)
    }

    func copy(_ texts: [String], _ what: String) {
        guard !texts.isEmpty else { return }
        app.outside.copy(texts.joined(separator: "\n"))
        say(texts.count == 1 ? "Copied the \(what): \(texts[0])" : "Copied \(texts.count) \(what)s")
    }

    private func showKeys() {
        closeOverlays()
        let view = KeysView(look, app.keyMap, app.ownCommands)
        view.onClose = { [weak self] in self?.closeOverlays() }
        putOver(view)
        keysView = view
        view.frame = root.bounds
    }
}
