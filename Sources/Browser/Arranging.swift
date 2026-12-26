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
        case .recent_files: showFiles()
        case .open_on_other_side: openOnOtherSide()
        case .two_panes: pane.beside == nil ? openSide() : closeSide()
        case .copy_to_other, .move_to_other: sendOver(command)
        default: break
        }
    }

    private func group(_ grouping: Grouping) {
        pane.grouping = grouping
        keepView { $0.group = grouping }
        if let cursor = pane.shown.cursor { active?.reveal(cursor) }
        if pane.view == .columns, grouping != .none { say("Column view has no groups. Use List or Grid view") }
    }

    // MARK: Two folders side by side

    /// The least a side needs to be of use.
    static let sideWidth: CGFloat = 250

    private func openSide() {
        guard root.bounds.width - 16 >= 2 * BrowserController.sideWidth + 1 else { return say("The window is too narrow for Split View") }
        top.stopEditing()
        keepScroll()
        let other = Pane(pane.folder, app.settings, home: app.surroundings.home)
        other.view = pane.view
        other.grouping = pane.grouping
        other.setSort(pane.shown.sort)
        other.setShowHidden(pane.model.showHidden)
        other.onRight = true
        other.owner = self
        other.folderView = { [weak app] in app?.folderView($0) }
        pane.beside = other
        other.go(pane.folder, item: pane.cursorPath.map(Paths.name))
        layout()
        showPane()
    }

    /// The folder the cursor is on, beside the one it is in.
    private func openOnOtherSide() {
        guard let folder = folderHere() else { return say("Only a folder can be opened in the other pane") }
        if pane.beside == nil { openSide() }
        pane.beside?.go(folder)
    }

    /// The side in use stays.
    private func closeSide() {
        keepScroll()
        pane.beside?.close()
        pane.beside = nil
        pane.onRight = false
        layout()
        showPane()
    }

    /// The other side of the tab is drawn again.
    func showBeside(moved: Bool) {
        guard let other = pane.beside, let area = otherArea else { return }
        area.show(other, noRows(other))
        area.name.title = sideName(other)
        area.showSelection(other, isActive: false)
        guard moved else { return }
        layout()
        if let view = area.flat(other) {
            view.scrollTo(other.scroll)
            other.shown.cursor.map(view.reveal)
        }
    }

    private func sideName(_ pane: Pane) -> String { pane.folder == app.surroundings.home ? "Home" : Paths.short(pane.folder, home: app.surroundings.home) }

    /// Puts the side in use, and the other one if there is room for it, into the space for the files.
    func placeSides(_ files: CGRect) {
        let pane = pane, isTwo = pane.beside != nil && files.width >= 2 * BrowserController.sideWidth + 1
        if let other = pane.beside, isTwo {
            let isNew = otherArea == nil
            if isNew { otherArea = FileArea(self, in: card, over: status) }
            let width = ((files.width - 1) / 2).rounded(.down)
            let left = CGRect(x: files.minX, y: files.minY, width: width, height: files.height)
            let right = CGRect(x: left.maxX + 1, y: files.minY, width: files.width - width - 1, height: files.height)
            area.name.title = sideName(pane)
            area.name.isInUse = true
            otherArea!.name.isInUse = false
            otherArea!.name.title = sideName(other)
            area.name.isHidden = false
            otherArea!.name.isHidden = false
            area.place(pane, in: pane.onRight ? right : left)
            otherArea!.place(other, in: pane.onRight ? left : right)
            if divider == nil {
                let line = PlainView(look.color(.line))
                card.addSubview(line)
                divider = line
            }
            divider!.frame = CGRect(x: left.maxX, y: files.minY, width: 1, height: files.height)
            if isNew { showBeside(moved: true) }
        } else {
            otherArea?.remove()
            divider?.removeFromSuperview()
            (otherArea, divider) = (nil, nil)
            area.name.isHidden = true
            area.place(pane, in: files)
        }
    }

    /// The pane whose rows a view shows, and its views.
    func side(of view: RowsView) -> (pane: Pane, area: FileArea) {
        if let other = pane.beside, let otherArea, otherArea.holds(view) { return (other, otherArea) }
        return (pane, area)
    }

    func turn(to view: RowsView) { if otherArea?.holds(view) == true { changeSides() } }
    func turn(to side: FileArea) { if side === otherArea { changeSides() } }

    /// The other side becomes the one in use. The views stay where they are.
    func changeSides() {
        guard let other = pane.beside, let next = otherArea else { return }
        renaming?.field.finish()
        top.stopEditing()
        keepScroll()
        let before = pane
        before.beside = nil
        other.beside = before
        panes[front] = other
        otherArea = area
        area = next
        isInSidebar = false
        sidebar.cursor = nil
        showAround()
        showRows()
        layout()
        showBeside(moved: false)
    }

    /// Tab goes from the sidebar to the left side, to the right one and round again. False without two sides,
    /// and for the step into the sidebar.
    func switchSide(backwards: Bool) -> Bool {
        guard otherArea != nil else { return false }
        let isLast = pane.onRight != backwards
        if isInSidebar {
            isInSidebar = false
            sidebar.cursor = nil
            if pane.onRight != backwards { changeSides() } else { showSelection() }
        } else if isLast && !sidebar.scroll.isHidden { return false } else { changeSides() }
        return true
    }

    /// Copies or moves what is chosen into the folder of the other side.
    private func sendOver(_ command: Command) {
        guard let other = pane.beside else { return say("Split View is off. \(app.keyMap.keys(for: .two_panes).first?.spelled ?? "View menu > Split View") turns it on") }
        guard otherArea != nil else { return say("The window is too narrow for the other pane") }
        guard question == nil, !isKeyHeld, let paths = chosen() else { return }
        guard other.folder != pane.folder else { return say("Both panes show the same folder") }
        guard other.archive == nil else { return say("The other pane shows an archive. Files can't be added to it") }
        guard other.state == .ready else { return say("The other folder can't be opened") }
        start(command == .copy_to_other ? .copy(paths, to: other.folder) : .move(paths, to: other.folder))
    }

    // MARK: Recent places

    private func showPlaces() {
        let lines = places(besides: pane.folder)
        let view = ChoiceView(look, hint: "Search recent folders", nothing: lines.isEmpty ? "No recent folders" : "No matching folder", lines)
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
            lines.append(Choice(id: "forget", title: "Clear Recent Folders", words: ["Forget"], rank: 1, sign: .symbol("xmark.circle")) { [weak self] in
                leave(self)
                self?.app.forgetRecent()
                self?.say("Recent folders cleared")
            })
        }
        return lines
    }

    // MARK: Recent files

    /// Those that were opened from here; what other programs opened, macOS does not tell.
    private func showFiles() {
        let home = app.surroundings.home
        func leave(_ view: BrowserController?) { view?.closeOverlays(); view?.isInSidebar = false }
        var lines = app.recentFiles.map { path in
            let name = Paths.name(path), folder = Paths.parent(path) ?? "/"
            var line = Choice(id: path, title: name, detail: folder == home ? "Home" : Paths.short(folder, home: home), words: [Paths.short(path, home: home)], sign: .symbol("doc")) { [weak self] in
                leave(self)
                self?.openAgain(path)
            }
            line.inTab = { [weak self] in leave(self); self?.openTab(folder, inFront: true, visit: .init(folder, item: name)) }
            return line
        }
        if !lines.isEmpty {
            lines.append(Choice(id: "forget", title: "Clear Recent Files and Folders", words: ["Forget"], rank: 1, sign: .symbol("xmark.circle")) { [weak self] in
                leave(self)
                self?.app.forgetRecent()
                self?.say("Recent files and folders cleared")
            })
        }
        let view = ChoiceView(look, hint: "Search recent files", nothing: lines.isEmpty ? "No recent files" : "No matching file", lines)
        view.opener = .recent_files
        show(view)
    }
    private func openAgain(_ path: String) {
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            let isThere = AskDisk.what(path) != .nothing
            DispatchQueue.main.async { [weak self] in
                Work.end()
                guard let self else { return }
                guard isThere else { return say("“\(Paths.name(path))” no longer exists") }
                app.opened(path)
                app.outside.open(URL(fileURLWithPath: path), with: nil) { _, error in
                    guard error != nil else { return }
                    DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.say("No app could open “\(Paths.name(path))”") } }
                }
            }
        }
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
