import AppKit
import BrowserCore
import FileWorker

/// The sidebar, and the mouse in the files.
extension BrowserController {
    // MARK: Sidebar

    func updatePlaces() {
        var rows = Places.from(look.settings.places, home: app.surroundings.home).map { SidebarView.Row(section: .places, place: $0) }
        rows += app.pins.places(home: app.surroundings.home).map { .init(section: .pins, place: $0) }
        if look.settings.disks {
            func row(_ disk: Disk) -> SidebarView.Row { .init(section: .disks, place: Place(title: disk.name, path: disk.path, symbol: disk.isImage ? "opticaldiscdrive" : disk.canEject ? "externaldrive" : "internaldrive"), disk: disk) }
            rows += app.disks.filter { !$0.isImage }.map(row)
            let images = look.settings.diskImages == .none ? [] : app.disks.filter(\.isImage)
            // One is what the user has just opened. Several are leftovers, and one row tells that they are there.
            let isFolded = look.settings.diskImages == .folded && images.count > 1
            if isFolded { rows.append(.init(section: .disks, place: Place(title: "\(images.count) disk images", path: "", symbol: "opticaldiscdrive"), fold: (images.count, showsImages))) }
            if !isFolded || showsImages { rows += images.map(row) }
        }
        sidebar.rows = rows
        showStatus()
    }
    func foldImages() {
        showsImages.toggle()
        updatePlaces()
    }
    func moveInSidebar(_ step: Int) {
        guard !sidebar.rows.isEmpty else { return }
        sidebar.cursor = min(sidebar.rows.count - 1, max(0, (sidebar.cursor ?? 0) + step))
    }
    func openSidebarRow() {
        guard let i = sidebar.cursor, sidebar.rows.indices.contains(i) else { return }
        guard sidebar.rows[i].isFolder else { return foldImages() }
        leaveSidebar()
        go(sidebar.rows[i].place.path)
    }
    func leaveSidebar() {
        isInSidebar = false
        sidebar.cursor = nil
        showSelection()
    }
    func togglePin(_ folder: String) {
        let was = app.pins.places(home: app.surroundings.home).contains { $0.path == folder }
        if app.togglePin(folder) { say(was ? "“\(Paths.name(folder))” unpinned from the sidebar" : "“\(Paths.name(folder))” pinned to the sidebar") } else { say("The pinned folders can't be saved") }
    }

    // MARK: Mouse in the rows

    private func leaveOtherAreas() {
        unsay()
        // Before the click is counted: the arrival of the renamed item then leaves the selection where the click put it.
        takeName()
        acts += 1
        top.stopEditing()
        suggestions.isHidden = true
        if isInSidebar { isInSidebar = false; sidebar.cursor = nil }
    }
    /// A click somewhere else takes the name that is being typed. macOS leaves the keyboard in the field, so it is done by hand.
    func takeName() { renaming?.field.finish() }
    /// A column that isn't the tab's own folder becomes it.
    func other(_ view: RowsView) -> String? {
        turn(to: view)
        return view === list || view === grid || view === columns.active ? nil : columns.path(of: view)
    }

    func rows(_ view: RowsView, pressed row: Int, _ modifiers: NSEvent.ModifierFlags) {
        turn(to: view)
        leaveOtherAreas()
        toDeselect = nil
        if let folder = other(view) { go(folder, item: view.model.name(row)); return }
        let shown = pane.shown
        pane.moving = .plain
        if modifiers.contains(.shift) { shown.setCursor(row, extending: true) } else if modifiers.contains(.command) { if shown.isSelected(row) { toDeselect = row } else { shown.toggle(row) } } else if !shown.isSelected(row) { shown.setCursor(row) }
        showSelection()
    }
    func rows(_ view: RowsView, released row: Int, _ modifiers: NSEvent.ModifierFlags) {
        if toDeselect == row, other(view) == nil {
            toDeselect = nil
            pane.shown.toggle(row)
            return showSelection()
        }
        guard modifiers.isDisjoint(with: [.shift, .command]), other(view) == nil else { return }
        pane.shown.setCursor(row)
        showSelection()
        if look.settings.singleClick { openChosen() }
    }
    func canUnfold(_ view: RowsView, _ row: Int) -> Bool { view.model === side(of: view).pane.model && side(of: view).pane.canUnfold(row) }
    func isUnfolded(_ view: RowsView, _ row: Int) -> Bool { side(of: view).pane.isUnfolded(row) }
    func rows(_ view: RowsView, unfolds row: Int) {
        turn(to: view)
        leaveOtherAreas()
        if pane.isUnfolded(row) { pane.fold(row) } else { pane.unfold(row) }
    }
    var placesToLook: @Sendable (String) -> Bool { app.placesToLook }
    func rows(_ view: RowsView, opened row: Int) {
        // The first click has opened it already.
        if look.settings.singleClick { return }
        leaveOtherAreas()
        if let folder = other(view) {
            let entry = view.model.entry(row), path = Paths.join(folder, view.model.name(row))
            if opensHere(view.model, row) { opensTab ? openTab(path) : go(path) } else { openFile(path, entry) }
            return
        }
        pane.shown.setCursor(row)
        if opensTab, opensHere(pane.shown, row) { moved(); return openTab(pane.path(row)) }
        openChosen()
    }
    private var opensTab: Bool { look.settings.doubleClick == .tab }
    func rows(_ view: RowsView, middleClicked row: Int) {
        takeName()
        let path = other(view).map { Paths.join($0, view.model.name(row)) } ?? pane.path(row)
        if opensHere(view.model, row) { openTab(path) }
    }
    func rows(_ view: RowsView, dragged over: IndexSet) {
        turn(to: view)
        leaveOtherAreas()
        guard other(view) == nil else { return }
        if over.isEmpty { pane.shown.deselect() } else { pane.shown.select(rows: over) }
        showSelection()
    }
    func rows(_ view: RowsView, menuFor row: Int?) -> NSMenu? {
        leaveOtherAreas()
        if let folder = other(view) { go(folder, item: row.map(view.model.name)) } else if let row, !pane.shown.isSelected(row) { pane.shown.setCursor(row); showSelection() }
        return row == nil ? menuForFolder() : menuForRows()
    }

    func rows(_ view: RowsView, showsMenuFor row: Int?) { rows(view, menuFor: row).map(popUp) }

    func popUp(_ menu: NSMenu) {
        guard let view = active else { return }
        let r = pane.shown.cursor.map(view.rect) ?? .zero
        app.popUp(menu, around: NSRect(x: r.minX + 60, y: r.minY, width: 0, height: r.height), in: view)
    }
}
