import AppKit
import BrowserCore

/// The views that show one folder: the list with its headings, the grid, the columns, and what is said
/// instead of rows. A window has one of these, and a second one for two folders side by side.
@MainActor final class FileArea {
    let header: HeaderView
    let list: RowsView
    let columns: ColumnsView
    let message: MessageView
    /// Made when it is first shown, and let go with its pictures when another view is.
    private(set) var grid: GridView?
    /// Which folder this side shows; only with two sides.
    let name: SideName
    /// Only while the files are in an archive.
    private(set) var bar: ArchiveBar?
    private(set) var searchBar: SearchBar?
    private unowned let owner: BrowserController
    private let card: NSView
    /// The tab's side that is on show here.
    private(set) weak var pane: Pane?

    init(_ owner: BrowserController, in card: NSView, over below: NSView? = nil) {
        self.owner = owner
        self.card = card
        let look = owner.look
        list = RowsView(look, .list, FolderModel())
        header = HeaderView(look, layout: { [weak list] in list?.layout })
        columns = ColumnsView(look, home: owner.app.surroundings.home)
        message = MessageView(look)
        name = SideName(look)
        // Below what may lie over the whole card, such as the tabs' and the status line.
        for view in [header, list.scroll, columns, message, name] as [NSView] { card.addSubview(view, positioned: below == nil ? .above : .below, relativeTo: below) }
        message.isHidden = true
        name.isHidden = true
        list.owner = owner
        columns.owner = owner
        columns.mayLook = { [weak app = owner.app] in app?.mayLook(into: $0) ?? false }
        columns.onResize = { [weak app = owner.app] width in app?.change { $0.millerWidth = width } }
        columns.iconFromMac = { [weak self] view, row in
            guard let self, let folder = columns.folder(of: view) else { return nil }
            let look = self.owner.look
            return look.symbols.icon(path: Paths.join(folder, view.model.name(row)), size: look.settings.iconSize) { [weak view] in view?.needsDisplay = true }
        }
        list.iconFromMac = { [weak self] row in self?.icon(row, self?.list) }
        header.onSort = { [weak self] key in self.map { $0.owner.turn(to: $0); $0.owner.sort(by: key) } }
        header.onMove = { [weak app = owner.app] column, other in app?.change { $0.move(column, to: other) } }
        header.onSwitch = { [weak self] column in
            guard let self else { return }
            self.owner.app.change { $0.turn(column) }
            guard self.owner.look.settings.columns.contains(column), !list.layout.others.contains(where: { $0.content == .column(column) }) else { return }
            self.owner.say("There is no room for “\(column.title)” yet. A wider window or a column less makes some")
        }
        header.onResize = { [weak app = owner.app] column, width in app?.change { $0.widths[column] = width } }
        message.onButton = { [weak self] in self.map { $0.owner.turn(to: $0); $0.owner.messageButton() } }
        name.onPress = { [weak self] in self.map { $0.owner.turn(to: $0) } }
    }

    private func icon(_ row: Int, _ view: RowsView?) -> CGImage? {
        guard let view, let pane else { return nil }
        return owner.look.symbols.icon(path: pane.path(row), size: view.iconSizeForMac) { [weak view] in view?.needsDisplay = true }
    }

    // MARK: The view on show

    /// The list or the grid; nil for columns.
    func flat(_ pane: Pane) -> RowsView? {
        switch pane.view {
        case .list: return list
        case .grid: return grid ?? makeGrid(pane)
        case .columns: return nil
        }
    }
    func active(_ pane: Pane) -> RowsView? { flat(pane) ?? columns.active }
    func holds(_ view: RowsView) -> Bool { view === list || view === grid || columns.shownRows.contains { $0 === view } }

    private func makeGrid(_ pane: Pane) -> GridView {
        self.pane = pane
        let view = GridView(owner.look, pane.shown)
        view.owner = owner
        view.dots.folder = pane.folder
        view.iconFromMac = { [weak self, weak view] row in self?.icon(row, view) }
        card.addSubview(view.scroll, positioned: .below, relativeTo: message)
        view.showPictures { [weak self] in self?.pane?.path($0) ?? "" }
        grid = view
        return view
    }

    private func dropGrid() {
        grid?.hidePictures()
        grid?.leave()
        grid = nil
    }

    // MARK: Showing

    /// Puts the tab's rows into the views.
    func show(_ pane: Pane, _ said: MessageView.Content?) {
        self.pane = pane
        for view in [list, grid].compactMap({ $0 }) { view.dots.folder = pane.folder; view.asked.folder = pane.folder }
        if list.model !== pane.shown { list.model = pane.shown } else { list.relayout() }
        list.showsPlaces = pane.found != nil
        list.spokenName = "Items in \(pane.title)"
        header.sort = pane.shown.sort
        header.rebuild()
        if let grid = flat(pane) as? GridView {
            if grid.model !== pane.shown { grid.model = pane.shown } else { grid.relayout() }
            grid.spokenName = "Items in \(pane.title)"
        }
        message.content = said
        fillBar(pane)
    }

    /// Only for a search on a disk; in an archive the conditions can be typed.
    private func wantsSearchBar(_ pane: Pane) -> Bool { pane.archive == nil && pane.state == .ready && owner.isSearching(in: pane) }
    /// The bar is to come or to go, so the views have to be placed again.
    func mustPlace(_ pane: Pane) -> Bool { wantsSearchBar(pane) != (searchBar != nil) }

    private func placeSearchBar(_ pane: Pane, _ files: inout CGRect) {
        guard wantsSearchBar(pane) else { searchBar?.removeFromSuperview(); searchBar = nil; return }
        let bar = searchBar ?? SearchBar(owner.look)
        if searchBar == nil {
            bar.onChange = { [weak self] text in self.map { $0.owner.turn(to: $0); $0.owner.search(text) } }
            bar.popUp = { [weak self] in self?.owner.app.outside.popUp($0, at: $1, in: $2) }
            card.addSubview(bar, positioned: .below, relativeTo: message)
            searchBar = bar
        }
        fillBar(pane)
        bar.frame = CGRect(x: files.minX, y: files.minY, width: files.width, height: SearchBar.height)
        files = CGRect(x: files.minX, y: bar.frame.maxY, width: files.width, height: max(0, files.height - SearchBar.height))
    }

    private func fillBar(_ pane: Pane) {
        searchBar?.text = pane.finding?.text ?? ""
        bar?.content = .init(name: Paths.name(pane.archive ?? ""), selected: pane.shown.selectedCount, key: owner.app.keyMap.keys(for: .extract).first?.map(\.symbols).joined(separator: " ") ?? "")
    }
    private func placeBar(_ pane: Pane, _ files: inout CGRect) {
        // Where nothing can be seen there is nothing to choose either.
        guard pane.archive != nil, pane.state == .ready else { bar?.removeFromSuperview(); bar = nil; return }
        let bar = bar ?? ArchiveBar(owner.look)
        if self.bar == nil {
            bar.onExtract = { [weak self] all in self.map { $0.owner.turn(to: $0); $0.owner.takeOut(all: all) } }
            card.addSubview(bar, positioned: .below, relativeTo: message)
            self.bar = bar
        }
        fillBar(pane)
        bar.frame = CGRect(x: files.minX, y: files.minY, width: files.width, height: ArchiveBar.height)
        files = CGRect(x: files.minX, y: bar.frame.maxY, width: files.width, height: max(0, files.height - ArchiveBar.height))
    }

    func showSelection(_ pane: Pane, isActive: Bool) {
        fillBar(pane)
        if pane.view == .columns { columns.show(pane, isActive: isActive) }
        for view in [list, grid].compactMap({ $0 }) {
            view.isActive = isActive
            view.needsDisplay = true
        }
    }

    // MARK: Places

    func place(_ pane: Pane, in frame: CGRect) {
        self.pane = pane
        var files = frame
        if !name.isHidden {
            name.frame = CGRect(x: files.minX, y: files.minY, width: files.width, height: SideName.height)
            files = CGRect(x: files.minX, y: name.frame.maxY, width: files.width, height: max(0, files.height - SideName.height))
        }
        placeBar(pane, &files)
        placeSearchBar(pane, &files)
        let isList = pane.view == .list
        header.isHidden = !isList || message.content != nil && pane.shown.listing.count == 0 && pane.state != .ready
        list.scroll.isHidden = !isList
        columns.isHidden = pane.view != .columns
        if pane.view == .grid, let grid = flat(pane) {
            grid.scroll.frame = files
            grid.relayout()
        } else { dropGrid() }
        list.scroll.frame = CGRect(x: files.minX, y: files.minY + HeaderView.height, width: files.width, height: max(0, files.height - HeaderView.height))
        list.relayout()
        header.frame = CGRect(x: files.minX, y: files.minY, width: files.width, height: HeaderView.height)
        header.rebuild()
        columns.frame = files
        message.frame = isList ? list.scroll.frame : files
        if owner.look.settings.listPictures, isList { list.showPictures { [weak self] in self?.pane?.path($0) ?? "" } } else { list.hidePictures() }
    }

    func redraw() {
        list.needsDisplay = true
        grid?.needsDisplay = true
        columns.redraw()
    }

    /// Somebody may have changed them.
    func lookAtTagsAgain() { ([list, grid].compactMap { $0 } + columns.shownRows).forEach { $0.dots.lookAgain(); $0.asked.lookAgain() } }

    func apply(_ look: Look) {
        for view in [header, message, name, bar, searchBar] as [ZonedView?] { view?.look = look }
        list.look = look
        grid?.look = look
        columns.apply(look)
    }

    func remove() {
        dropGrid()
        list.hidePictures()
        list.leave()
        columns.leave()
        for view in [header, message, name, bar, searchBar] as [NSView?] { view?.removeFromSuperview() }
    }
}

/// The name above one of two sides. The one in use is underlined and written stronger.
@MainActor final class SideName: ZonedView {
    static let height: CGFloat = 28
    var title = "" { didSet { if title != oldValue { rebuild() } } }
    var isInUse = false { didSet { if isInUse != oldValue { rebuild() } } }
    var onPress: () -> Void = {}

    override func makeZones() -> [Zone] { [Zone(rect: bounds, name: title, isOn: isInUse, action: { [weak self] in self?.onPress() })] }
    override func paint(_ p: Painter) {
        let x = RowLayout.inset + 10
        p.symbol("folder.fill", isInUse ? .folder : .muted, at: CGPoint(x: x + 7, y: bounds.midY), size: 11)
        p.text(title, isInUse ? .strong : .normal, isInUse ? .text : .muted, x: x + 24, middle: bounds.midY, width: bounds.width - x - 36, cutMiddle: true)
        let line = isInUse ? CGRect(x: RowLayout.inset + 2, y: bounds.maxY - 2, width: bounds.width - 2 * RowLayout.inset - 4, height: 2)
            : CGRect(x: RowLayout.inset + 2, y: bounds.maxY - 1, width: bounds.width - 2 * RowLayout.inset - 4, height: 1)
        p.fill(line, isInUse ? .accent : .line, radius: 1)
    }
}
