import AppKit
import BrowserCore
import FileWorker

/// Grid, groups, two folders side by side and recent places.
extension BrowserController {
    func arrange(_ command: Command) {
        switch command {
        case .view_grid: set(Settings.View.grid)
        case .group_none: group(.none)
        case .group_kind: group(.kind)
        case .group_changed: group(.changed)
        case .group_size: group(.size)
        case .bigger: resize(1)
        case .smaller: resize(-1)
        case .usual_zoom: resize(0)
        case .recent_places: showPlaces()
        default: break
        }
    }

    private func group(_ grouping: Grouping) {
        pane.grouping = grouping
        app.prefer { $0.group = grouping }
        if let cursor = pane.shown.cursor { active?.reveal(cursor) }
        if pane.view == .columns, grouping != .none { say("Columns have no groups; list and grid show them") }
    }

    // MARK: Recent places

    private func showPlaces() {
        let lines = places(besides: pane.folder)
        let view = ChoiceView(look, hint: "Where do you want to go?", nothing: lines.isEmpty ? "You have not been anywhere else yet" : "No place is called that", lines)
        view.opener = .recent_places
        show(view)
    }

    /// The folders visited lately, then the pinned ones and the disks, each once.
    private func places(besides here: String) -> [Choice] {
        let home = app.surroundings.home
        var seen: Set<String> = [here], lines: [Choice] = []
        func leave(_ view: BrowserController?) { view?.closeOverlays(); view?.isInSidebar = false }
        func add(_ path: String, _ title: String, _ symbol: String) {
            guard seen.insert(path).inserted else { return }
            // "~" alone beside a name says nothing.
            let above = path == home ? "" : Paths.parent(path).map { $0 == home ? "" : Paths.short($0, home: home) } ?? ""
            var line = Choice(id: path, title: title, detail: above, words: [Paths.short(path, home: home)], sign: .symbol(symbol)) { [weak self] in leave(self); self?.go(path) }
            line.inTab = { [weak self] in leave(self); self?.openTab(path, inFront: true) }
            lines.append(line)
        }
        let recent = app.recent
        for path in recent { add(path, path == home ? "Home" : Paths.name(path), "clock") }
        for pin in app.pins.places(home: home) { add(pin.path, pin.title, "pin.fill") }
        for disk in app.disks where !disk.isImage { add(disk.path, disk.name, disk.canEject ? "externaldrive" : "internaldrive") }
        if !recent.isEmpty {
            lines.append(Choice(id: "forget", title: "Forget all recent places", rank: 1, sign: .symbol("xmark.circle")) { [weak self] in
                leave(self)
                self?.app.forgetRecent()
                self?.say("The list of recent places is empty now")
            })
        }
        return lines
    }

    // MARK: List and grid

    /// The view of the tab in front, unless it shows columns.
    var flat: RowsView? {
        switch pane.view {
        case .list: return list
        case .grid: return grid ?? makeGrid()
        case .columns: return nil
        }
    }

    private func makeGrid() -> GridView {
        let view = GridView(look, pane.shown)
        view.owner = self
        view.iconFromMac = { [weak self, weak view] row in
            guard let self, let view else { return nil }
            return look.symbols.icon(path: pane.path(row), size: view.side) { [weak view] in view?.needsDisplay = true }
        }
        message.superview?.addSubview(view.scroll, positioned: .below, relativeTo: message)
        view.showPictures { [weak self] in self?.pane.path($0) ?? "" }
        grid = view
        return view
    }

    func showGrid() {
        guard let view = flat as? GridView else { return }
        if view.model !== pane.shown { view.model = pane.shown } else { view.relayout() }
        view.spokenName = "Items in \(pane.title)"
    }

    func placeGrid(_ frame: CGRect) {
        guard pane.view == .grid, let view = flat else {
            grid?.hidePictures()
            grid?.scroll.removeFromSuperview()
            grid = nil
            return
        }
        view.scroll.frame = frame
        view.relayout()
    }

    // MARK: Moving

    /// Up and down go to the same column of another line; past a heading as well.
    func moveLines(_ lines: Int, extending: Bool = false) {
        guard let view = active, view.model === pane.shown, let cursor = pane.shown.cursor else { return move(lines, extending: extending) }
        moveTo(view.flow.step(from: cursor, lines: lines), extending: extending)
    }

    static func sideways(_ chords: [KeyChord]) -> Int {
        guard let chord = chords.first, chord.modifiers.isSubset(of: .shift) else { return 0 }
        return ["left", "h", "H"].contains(chord.key) ? -1 : ["right", "l"].contains(chord.key) ? 1 : 0
    }

    /// In the grid left and right go to the item beside; true if that is what the key meant.
    func stepSideways(_ step: Int) -> Bool {
        guard sideways == step, pane.view == .grid, !isInSidebar else { return false }
        move(step)
        return true
    }

    /// Shift with left or right makes the selection longer. Nil for every other key.
    func gridKey(_ chords: [KeyChord]) -> Bool? {
        guard sideways != 0, pane.view == .grid, !isInSidebar, chords.first?.modifiers == .shift, app.keyMap.command(for: [chords[0]]) == nil else { return nil }
        move(sideways, extending: true)
        return true
    }

    // MARK: Size

    /// In the grid the pictures, elsewhere the text. 0 goes back to what the settings file says.
    private func resize(_ step: Int) {
        keepScroll()
        if pane.view == .grid {
            let sizes: [Double] = [32, 48, 64, 72, 96, 128, 160, 192, 256], now = app.settings.gridSize
            let next = step == 0 ? app.file.gridSize : step > 0 ? sizes.first { $0 > now } ?? now : sizes.last { $0 < now } ?? now
            guard next != now else { return }
            app.change { $0.gridSize = next }
        } else {
            let now = app.settings.fontSize, next = step == 0 ? app.file.fontSize : min(24, max(9, now + Double(step)))
            guard next != now else { return }
            app.changeText { $0.fontSize = next }
        }
        if let cursor = pane.shown.cursor { active?.reveal(cursor) }
    }
}
