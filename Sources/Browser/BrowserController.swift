import AppKit
import BrowserCore
import FileWorker

/// One window: its tabs, its views, and what every command does in it.
@MainActor final class BrowserController: NSObject, NSWindowDelegate, PaneOwner, RowsOwner {
    unowned let app: App
    let window: BrowserWindow
    var panes: [Pane] = []
    private(set) var front = 0
    var pane: Pane { panes[front] }
    var look: Look { app.look }

    let root: PlainView
    let card: PlainView
    let top: TopBar
    let sidebar: SidebarView
    let tabs: TabsView
    /// Only while the window is transparent.
    private var glass: GlassView?
    let status: StatusView
    let preview: PreviewView
    /// The views of the side in use, and those of the other one while two folders are side by side.
    var area: FileArea!
    var otherArea: FileArea?
    var divider: PlainView?
    var header: HeaderView { area.header }
    var list: RowsView { area.list }
    var columns: ColumnsView { area.columns }
    var message: MessageView { area.message }
    var grid: GridView? { area.grid }
    private let suggestions: SuggestionsView
    private let grip = GripView()
    private(set) var keysView: KeysView?
    private(set) var palette: ChoiceView?
    private(set) var about: AboutView?
    private(set) var info: InfoView?
    var renameSheet: RenameView?
    var isLookingIntoTrash = false
    let quickLook = QuickLook()
    private(set) lazy var spring = Spring(self)
    private let previewLoader = PreviewLoader()

    /// This window's own; new windows begin with what was chosen last.
    private(set) var showsSidebar: Bool
    private(set) var showsPreview: Bool
    var isInSidebar = false
    /// The key that is being handled comes from macOS repeating it.
    private(set) var isKeyHeld = false
    var question: QuestionView?
    /// The field that had the keys before a question came, and what was selected in it.
    var interrupted: (field: NSTextField, selection: NSRange)?
    /// Questions that came while another one was open or a name was being typed.
    var waiting: [QuestionView.Content] = []
    /// Goes up with everything the user does here.
    private(set) var acts = 0
    /// Until then letters are dropped, because they were meant for something that is gone.
    private var deafUntil: DispatchTime?
    func ignoreLetters() { deafUntil = .now() + app.outside.patience }
    /// The name that is being changed in its row, with the row's name and path.
    var renaming: (field: NameField, name: String, path: String)?
    private(set) var isClosed = false
    private var reader = KeyReader()
    /// -1 or 1 while the key that is being handled points left or right.
    var sideways = 0
    /// Shift+Tab goes round the other way.
    private var isBackwards = false
    /// What was asked about the items that are dragged, for pinning.
    var draggedFolders: (paths: [String], areAll: Bool)?
    private var said: String?
    private var saidTimer: Timer?

    init(_ app: App, folders: [String], front: Int = 0, item: String? = nil, size: NSSize) {
        self.app = app
        let look = app.look, s = app.settings
        panes = folders.map { Pane($0, s, home: app.surroundings.home) }
        self.front = min(max(0, front), folders.count - 1)
        panes.forEach { $0.folderView = { [weak app] in app?.folderView($0) } }
        // The folder is read while the window is being made.
        panes[self.front].go(folders[self.front], item: item)

        window = BrowserWindow(size: size)
        root = PlainView(look.color(.window))
        card = PlainView(look.color(.panel), radius: look.radius)
        top = TopBar(look)
        sidebar = SidebarView(look)
        tabs = TabsView(look)
        status = StatusView(look)
        preview = PreviewView(look)
        suggestions = SuggestionsView(look)
        showsSidebar = s.sidebar
        showsPreview = s.preview
        super.init()

        window.controller = self
        window.delegate = self
        window.contentView = root
        showGround()
        [top, sidebar.scroll, card, grip].forEach(root.addSubview)
        [tabs, status, preview].forEach(card.addSubview)
        area = FileArea(self, in: card, over: status)
        root.addSubview(suggestions)
        suggestions.isHidden = true
        panes.forEach { $0.owner = self }
        connect()
        root.onLayout = { [weak self] in self?.layout() }
        updatePlaces()
        showPane()
        layout()
    }

    private func connect() {
        top.run = { [weak self] in self?.run($0) }
        top.onCrumb = { [weak self] path in self?.go(path) }
        top.onCrumbTab = { [weak self] in self?.openTab($0) }
        top.onText = { [weak self] in self?.typed($0, $1) }
        top.onLeave = { [weak self] in self?.leftField($0, $1, $2) }
        top.onPathKey = { [weak self] in self?.pathKey($0) ?? false }
        suggestions.onChoose = { [weak self] in self?.leftField(.path, $0, .enter) }
        sidebar.onOpen = { [weak self] in self?.isInSidebar = false; self?.go($0.path) }
        sidebar.onOpenTab = { [weak self] in self?.openTab($0.path) }
        sidebar.onDragOver = { [weak self] place, info in self?.dragOver(place?.path, info) ?? [] }
        sidebar.onDrop = { [weak self] place, info in self?.dropped(on: place.path, info) ?? false }
        sidebar.onDragLeft = { [weak self] in self?.dragLeft() }
        sidebar.canPin = { [weak self] in self?.canPin($0) ?? false }
        sidebar.onPin = { [weak self] in self?.pin($0, before: $1) ?? false }
        sidebar.onMovePin = { [weak self] in self?.movePin($0, before: $1) }
        tabs.onDragOver = { [weak self] i, info in self.flatMap { me in i.map { me.dragOver(me.panes[$0].folder, info, as: .tab($0)) } ?? me.dragOver(nil, info) } ?? [] }
        tabs.onDrop = { [weak self] i, info in self.map { $0.dropped(on: $0.panes[i].folder, info) } ?? false }
        tabs.onDragLeft = { [weak self] in self?.dragLeft() }
        top.onDragOver = { [weak self] in self?.dragOver($0, $1) ?? [] }
        top.onDrop = { [weak self] in self?.dropped(on: $0, $1) ?? false }
        top.onDragLeft = { [weak self] in self?.dragLeft() }
        sidebar.onFold = { [weak self] in self?.foldImages() }
        sidebar.onEject = { [weak self] in self?.eject($0.path, $0.title) }
        sidebar.onMenu = { [weak self] in self?.menu(for: $0) }
        tabs.onSelect = { [weak self] in self?.selectTab($0) }
        tabs.onClose = { [weak self] in self?.closeTab($0) }
        tabs.onNew = { [weak self] in self?.run(.new_tab) }
        tabs.onMove = { [weak self] in self?.moveTab($0, $1) }
        preview.onResize = { [weak app] width in app?.change { $0.previewWidth = width } }
        grip.onDrag = { [weak app] x in app?.change { $0.sidebarWidth = min(400, max(140, Double(x))) } }
        quickLook.onKey = { [weak self] in self?.handle($0) ?? false }
    }

    // MARK: Layout

    /// Too narrow for everything: first the preview goes, then the sidebar.
    private var room: (sidebar: Bool, preview: Bool) {
        let width = root.bounds.width, s = look.settings, least: CGFloat = pane.beside == nil ? 380 : 2 * BrowserController.sideWidth + 1
        var sidebar = showsSidebar, preview = showsPreview
        func rest() -> CGFloat { width - (sidebar ? s.sidebarWidth : s.spacing) - s.spacing - (preview ? s.previewWidth : 0) }
        if rest() < least { preview = false }
        if rest() < least { sidebar = false }
        return (sidebar, preview)
    }

    func layout() {
        let size = root.bounds.size, s = look.settings, room = room
        guard size.width > 0, size.height > 0 else { return }
        window.placeButtons()
        let left: CGFloat = room.sidebar ? s.sidebarWidth : s.spacing
        top.frame = CGRect(x: 0, y: 0, width: size.width, height: TopBar.height)
        top.content.left = room.sidebar ? max(90, left) : 90
        sidebar.scroll.isHidden = !room.sidebar
        sidebar.scroll.frame = CGRect(x: 0, y: TopBar.height, width: left, height: size.height - TopBar.height)
        sidebar.relayout()
        grip.isHidden = !room.sidebar
        grip.frame = CGRect(x: left - 3, y: TopBar.height, width: 6, height: size.height - TopBar.height)
        card.frame = CGRect(x: left, y: TopBar.height, width: size.width - left - s.spacing, height: size.height - TopBar.height - s.spacing)
        glass?.frame = root.bounds

        let inner = card.bounds, showsTabs = s.tabsAlways || panes.count > 1
        let above = showsTabs ? TabsView.height : 6, below = s.statusLine || app.warning != nil ? StatusView.height : 6
        let filesWidth = inner.width - (room.preview ? s.previewWidth : 0), isLeft = room.preview && s.previewSide == .left, x = isLeft ? s.previewWidth : 0
        tabs.isHidden = !showsTabs
        tabs.frame = CGRect(x: x, y: 0, width: filesWidth, height: TabsView.height)
        status.isHidden = below < StatusView.height
        status.frame = CGRect(x: 0, y: inner.height - StatusView.height, width: inner.width, height: StatusView.height)
        preview.isHidden = !room.preview
        preview.frame = CGRect(x: isLeft ? 0 : filesWidth, y: 0, width: s.previewWidth, height: inner.height - below)

        placeSides(CGRect(x: x, y: above, width: filesWidth, height: max(0, inner.height - above - below)))
        placeSuggestions()
        keysView?.frame = root.bounds
        palette?.frame = root.bounds
        about?.frame = root.bounds
        info?.frame = root.bounds
        renameSheet?.frame = root.bounds
        question?.frame = root.bounds
        placeNameField()
    }

    /// What the window stands on: its colour, or that colour over what is behind the window.
    private func showGround() {
        let share = 1 - look.settings.transparency / 100, isSolid = share == 1
        window.appearance = look.appearance
        window.isOpaque = isSolid
        window.backgroundColor = isSolid ? look.palette[.window].nsColor : .clear
        root.color = isSolid ? look.color(.window) : .clear
        if isSolid { glass?.removeFromSuperview(); glass = nil; return }
        let glass = glass ?? GlassView()
        glass.tint.color = look.color(.window).copy(alpha: share)!
        root.addSubview(glass, positioned: .below, relativeTo: nil)
        self.glass = glass
    }

    /// After a change of the settings or the colours.
    func apply(_ before: Settings) {
        let now = app.settings
        if now.sidebar != before.sidebar { showsSidebar = now.sidebar }
        if now.preview != before.preview { showsPreview = now.preview }
        previewLoader.cancel()
        for pane in panes.flatMap(\.sides) {
            pane.searchLimit = Int(now.searchLimit)
            if now.view != before.view { pane.view = now.view }
            if now.sort != before.sort { pane.setSort(now.sort) }
            if now.group != before.group { pane.grouping = now.group }
            if now.showHidden != before.showHidden { pane.setShowHidden(now.showHidden) }
        }
        if now.sort != before.sort { columns.setSort(now.sort) }
        if now.showHidden != before.showHidden { columns.setShowHidden(now.showHidden) }
        showGround()
        card.color = look.color(.panel)
        card.radius = look.radius
        keepScroll()
        for view in [top, sidebar, tabs, status, suggestions] as [ZonedView] { view.look = look }
        preview.look = look
        question?.look = look
        divider?.color = look.color(.line)
        area.apply(look)
        otherArea?.apply(look)
        reader.reset()
        closeOverlays()
        updatePlaces()
        showPane()
        layout()
    }

    /// Widths that were dragged; nothing else changed.
    func applyWidths() {
        columns.width = look.settings.millerWidth
        otherArea?.columns.width = look.settings.millerWidth
        layout()
    }

    // MARK: Showing the tab in front

    func pane(_ pane: Pane, changed what: Pane.Change) {
        if pane === self.pane.beside {
            if what != .nothing { showBeside(moved: what == .folder) }
            return lookAtTagsAgain()
        }
        guard pane === self.pane else { if what == .folder { updateTabs() }; return }
        switch what {
        case .folder: showPane()
        case .rows: showRows(); lookAtTagsAgain()
        case .nothing: lookAtTagsAgain()
        case .selection: showSelection()
        }
    }
    func pane(_ pane: Pane, unfolded folder: String) { app.entered(folder) }
    func pane(_ pane: Pane, says message: String) { if pane === self.pane || pane === self.pane.beside { say(message) } }

    private func updateTabs() {
        tabs.items = panes.map { .init(title: $0.title, path: $0.folder) }
        tabs.front = front
    }

    func showPane() {
        let pane = pane
        app.forgetArchives()
        if pane.state == .ready {
            app.entered(pane.folder)
            if pane.archive == nil { app.visited(pane.folder) }
        }
        showAround()
        showRows()
        layout()
        if let flat {
            flat.scrollTo(pane.scroll)
            pane.shown.cursor.map(flat.reveal)
        }
        showBeside(moved: true)
    }

    /// What stands around the files and tells of the side in use.
    func showAround() {
        let pane = pane
        updateTabs()
        window.title = pane.title
        window.representedURL = nil
        top.content.crumbs = Paths.crumbs(pane.folder, home: app.surroundings.home, inFull: look.settings.pathInFull, isShort: true)
        top.content.canGoBack = pane.history.canGoBack
        top.content.canGoForward = pane.history.canGoForward
        top.content.view = pane.view
        sidebar.folder = pane.folder
    }

    func redrawRows() {
        area.redraw()
        otherArea?.redraw()
    }

    func lookAtTagsAgain() {
        area.lookAtTagsAgain()
        otherArea?.lookAtTagsAgain()
    }

    func showRows() {
        let pane = pane
        top.content.findText = pane.finding?.text ?? ""
        if let kind = pane.finding?.kind { top.content.findKind = kind }
        let before = message.content == nil
        area.show(pane, noRows(pane))
        if before != (message.content == nil) { layout() }
        placeNameField()
        showSelection()
    }

    func showSelection() {
        area.showSelection(pane, isActive: !isInSidebar)
        active?.tellScreenReader()
        showStatus()
        showPreview()
        quickLook.show(pane.chosenPaths)
    }

    func noRows(_ pane: Pane) -> MessageView.Content? {
        switch pane.state {
        case .failed(.noPermission):
            if pane.folder == app.surroundings.home + "/.Trash" {
                return .init(symbol: "lock", title: "macOS keeps the Trash closed", text: "Allow “Full Disk Access” for \(Product.name) in System Settings,\nunder Privacy & Security, and start it again.", button: "Try again")
            }
            return .init(symbol: "lock", title: "This folder can't be opened", text: "Your user account or macOS doesn't allow it.", button: "Try again")
        case .failed(.missing) where pane.folder == Trash.inHome(app.surroundings.home): return .init(symbol: "trash", title: "The Trash is empty")
        case .failed(.missing), .failed(.notAFolder): return .init(symbol: "questionmark.folder", title: "This folder is not there", button: "Try again")
        case .failed(.archive(let path, nil)): return .init(symbol: "lock", title: "“\(Paths.name(path))” is locked", text: "Even the names in it need the password.", button: "Extract")
        case .failed(.archive(let path, let why?)): return .init(symbol: "exclamationmark.triangle", title: "“\(Paths.name(path))” can't be looked into", text: why.prefix(1).uppercased() + why.dropFirst(), button: "Try again")
        case .failed(let error):
            let reason = if case .other(let n) = error { String(cString: strerror(n)) } else { "" }
            return .init(symbol: "exclamationmark.triangle", title: "This folder can't be read", text: reason, button: "Try again")
        case .reading: return nil
        case .ready: break
        }
        guard pane.shown.count == 0 else { return nil }
        if let finding = pane.finding, !finding.text.isEmpty {
            if pane.isSearching { return nil }
            return .init(symbol: "magnifyingglass", title: "Nothing with “\(finding.text)”", text: finding.kind == .filter ? "in this folder" : "in this folder and all below it" + (pane.searchLeftOut.isEmpty ? "" : ",\nwithout \(leftOut(pane)), where you have not been yet"),
                         button: finding.kind == .filter ? "Search below this folder" : nil)
        }
        // In columns an empty folder is just an empty column.
        guard pane.view != .columns || pane.model.count > 0 else { return nil }
        let hidden = pane.model.hiddenCount, all = pane.model.listing
        // The notes that macOS keeps there are not something that was thrown away.
        if Trash.holds(pane.folder, home: app.surroundings.home), all.entries.indices.allSatisfy({ all.name($0) == ".DS_Store" }) {
            return .init(symbol: "trash", title: "The Trash is empty")
        }
        return .init(symbol: "folder", title: "Empty", text: hidden > 0 ? "\(Wording.count(hidden, "hidden item")) here" : "", button: hidden > 0 ? "Show hidden files" : nil)
    }

    private func leftOut(_ pane: Pane) -> String { pane.searchLeftOut.prefix(3).map(Paths.name).joined(separator: ", ") + (pane.searchLeftOut.count > 3 ? " and others" : "") }

    func messageButton() {
        if case .failed(.archive(_, nil)) = pane.state { run(.extract) } else if case .failed = pane.state { run(.refresh) } else if pane.finding != nil { beginFinding(.search) } else { run(.toggle_hidden) }
    }

    /// The view that shows the rows of this tab.
    var active: RowsView? { area.active(pane) }
    var flat: RowsView? { area.flat(pane) }

    // MARK: The line at the bottom

    func showStatus() {
        var content = StatusView.Content()
        let shown = pane.shown
        if !reader.begun.isEmpty {
            content.begun = reader.begun.symbols
            content.keys = app.keyMap.continuations(of: reader.begun).map { ($0.keys, $0.command.title) }
        } else if let job = changes.job(of: self), let first = changes.jobs.first, job !== first {
            content.left = "\(job.title) waits until this is done: \(first.title)"
        } else if let job = changes.job(of: self), seconds(since: job.began) > 0.4 || job.isPaused {
            let next = changes.jobs.dropFirst().first { $0.window === self }
            content.left = (job.isPaused ? "Paused: " : next.map { "Then: \($0.title)  ·  Now: " } ?? "") + job.title + (job.progress.map { $0.name.isEmpty ? "" : "  ·  " + $0.name } ?? "")
            content.progress = job.progress?.part ?? -1
            content.pause = job.isPaused
            content.pace = changes.pace(of: job) ?? ""
            content.waiting = changes.jobs.count - 1
        } else if let said { content.left = said } else if let measuring = pane.measuring {
            content.left = "Measuring the folders" + (measuring.bytes > 0 ? ", \(look.settings.wording.size(measuring.bytes)) so far" : "")
            content.progress = -1
        } else if let warning = app.warning {
            content.left = warning
            content.isWarning = true
        } else {
            var parts: [String] = []
            if let finding = pane.finding, !finding.text.isEmpty {
                if finding.kind == .filter { parts.append("\(Wording.grouped(shown.count)) of \(Wording.count(pane.model.listing.count - pane.model.hiddenCount, "item"))") } else {
                    parts.append("\(Wording.grouped(shown.count)) found" + (pane.isSearching ? ", still searching…" : pane.searchReachedLimit ? "; the search stopped there" : pane.searchLeftOut.isEmpty ? "" : ", without " + leftOut(pane)))
                }
            } else if pane.state == .reading { parts.append("Reading…") } else if pane.state == .ready { parts.append(Wording.count(shown.count, "item")) }
            if shown.selectedCount > 0 {
                parts.append("\(Wording.grouped(shown.selectedCount)) selected")
                let size = shown.selectedSize
                if size > 0 { parts.append(look.settings.wording.size(size)) }
            }
            if pane.moving != .plain { parts.append(pane.moving == .range ? "moving selects, v ends it" : "s selects, esc ends it") }
            content.left = parts.joined(separator: "  ·  ")
        }
        if let disk = Disk.holding(pane.folder, in: app.disks), disk.total > 0 { content.right = look.settings.wording.size(disk.free) + " free" }
        status.onStop = { [weak self] in self?.run(.stop_change) }
        status.onPause = { [weak self] in self?.run(.pause_change) }
        status.onWaiting = { [weak self] in self?.showWaiting() }
        status.onWarning = { [weak self] in self?.run(.open_settings_file) }
        status.content = content
    }

    /// Shows a sentence for a few seconds, or until the next key.
    func say(_ text: String) {
        said = text
        saidTimer?.invalidate()
        saidTimer = Timer.scheduledTimer(withTimeInterval: app.outside.readingTime, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.unsay() } }
        showStatus()
    }
    private func unsay() {
        guard said != nil else { return }
        said = nil
        saidTimer?.invalidate()
        showStatus()
    }

    // MARK: Preview

    private func showPreview() {
        guard room.preview else { previewLoader.cancel(); preview.preview = nil; return }
        let shown = pane.shown
        if shown.selectedCount > 1 {
            previewLoader.cancel()
            let size = shown.selectedSize
            preview.preview = Preview(name: "\(Wording.grouped(shown.selectedCount)) selected", symbol: "square.on.square", facts: size > 0 ? [("Size", look.settings.wording.size(size))] : [])
            return
        }
        guard let row = shown.cursor else { previewLoader.cancel(); preview.preview = nil; return }
        let kind = shown.kind(row), name = Paths.name(shown.name(row))
        let item = PreviewLoader.Item(path: pane.path(row), name: name, entry: shown.entry(row), kind: kind, ending: shown.listing.fileExtension(Int(shown.rows[row])),
                                      mayLook: !shown.entry(row).flags.contains(.linkToFolder) && app.mayLook(into: pane.path(row)), archive: pane.archive)
        previewLoader.load(item, side: look.settings.previewWidth - 40, look) { [weak self] in self?.preview.preview = $0 }
    }

    // MARK: Going

    func go(_ folder: String, item: String? = nil) {
        top.stopEditing()
        keepScroll()
        pane.go(folder, item: item, ready: pane.view == .columns ? columns.model(of: folder) : nil)
    }
    func keepScroll() {
        if let flat, flat.superview != nil { pane.scroll = flat.scroll.contentView.bounds.minY }
        if let other = pane.beside, let view = otherArea?.flat(other), view.superview != nil { other.scroll = view.scroll.contentView.bounds.minY }
    }

    /// Opens a path that was typed or came from another program: a folder, or a file in its folder.
    func open(typed: String) {
        let path = Paths.expand(typed, from: pane.folder, home: app.surroundings.home)
        // Even asking what a path is can take long on a network disk.
        DispatchQueue.global(qos: .userInitiated).async {
            let isFile = AskDisk.what(path) == .file
            DispatchQueue.main.async { [weak self] in
                if isFile, let folder = Paths.parent(path) { self?.go(folder, item: Paths.name(path)) } else { self?.go(path) }
            }
        }
    }

    private func enter(_ row: Int, evenOthers: Bool = false) {
        let entry = pane.shown.entry(row)
        guard opensHere(pane.shown, row) || evenOthers && (entry.flags.contains(.package) || entry.isReadableFile) else { return }
        // An archive in an archive has to come out first.
        if pane.archive != nil, !entry.opensAsFolder { return sayTakeOut() }
        go(pane.path(row))
    }
    /// Folders, and archives as if they were folders.
    private func opensHere(_ model: FolderModel, _ row: Int) -> Bool {
        let entry = model.entry(row)
        return entry.opensAsFolder || model.listing.archive == nil && Inside.opens(model.listing.fileExtension(Int(model.rows[row])), entry)
    }

    /// Folders open here, files with their program.
    private func openChosen() {
        let shown = pane.shown
        // Nothing is selected: first show where the cursor is, the next Return opens it.
        if shown.selectedCount == 0, let row = shown.cursor { shown.setCursor(row); return moved() }
        let rows = shown.selectedRows
        if rows.count == 1, opensHere(shown, rows[0]) { enter(rows[0]); return }
        guard !isTooMuch(rows.count) else { return }
        for row in rows {
            let path = pane.path(row), entry = shown.entry(row)
            if opensHere(shown, row) { openTab(path, inFront: false) } else { openFile(path, entry) }
        }
    }
    private func isTooMuch(_ count: Int) -> Bool {
        if count > 30 { say("Opening \(Wording.grouped(count)) at once is too much; 30 is the most") }
        return count > 30
    }
    private func openFile(_ path: String, _ entry: Entry, with program: URL? = nil) {
        guard !isInArchive(path) else { return sayTakeOut() }
        let name = Paths.name(path), url = URL(fileURLWithPath: path, isDirectory: entry.opensAsFolder || entry.flags.contains(.package))
        if entry.flags.contains(.brokenLink) { return say("There is nothing where “\(name)” leads") }
        if entry.flags.contains(.special) { return say("“\(name)” is not a file that can be opened") }
        let done: @Sendable (NSRunningApplication?, Error?) -> Void = { _, error in
            guard error != nil else { return }
            DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.say("No program could open “\(name)”") } }
        }
        // An alias is a small file. It is looked at away from the main thread before it is opened.
        guard program == nil, entry.size < 1 << 20, entry.flags.isDisjoint(with: [.link, .folder]) else { return app.outside.open(url, with: program, done: done) }
        follow(path) { [weak self] in self?.app.outside.open(url, with: nil, done: done) }
    }
    func openChosen(with program: URL) {
        let rows = pane.shown.selectedRows.filter { !pane.shown.entry($0).opensAsFolder }
        guard !isTooMuch(rows.count) else { return }
        for row in rows { openFile(pane.path(row), pane.shown.entry(row), with: program) }
    }

    // MARK: Tabs

    func openTab(_ folder: String, inFront: Bool? = nil, visit: History.Visit? = nil) {
        guard panes.count < 32 else { return say("There are 32 tabs already") }
        let new = Pane(folder, app.settings, home: app.surroundings.home)
        new.view = pane.view
        new.owner = self
        new.folderView = { [weak app] in app?.folderView($0) }
        panes.insert(new, at: front + 1)
        new.go(folder, item: visit?.item)
        if inFront ?? look.settings.newTabInFront { selectTab(front + 1) } else { updateTabs(); layout() }
    }

    func selectTab(_ i: Int) {
        guard panes.indices.contains(i), i != front || tabs.front != front else { return }
        top.stopEditing()
        keepScroll()
        front = i
        isInSidebar = false
        if pane.isUnread { pane.go(pane.folder, item: pane.history.current.item) } else { pane.refresh() }
        pane.beside?.refresh()
        showPane()
    }

    func closeTab(_ i: Int) {
        guard panes.indices.contains(i) else { return }
        guard panes.count > 1 || windowShouldClose(window) else { return }
        app.closedTabs.append(.init(panes[i].folder, item: panes[i].model.cursor.map(panes[i].model.name)))
        guard panes.count > 1 else { window.close(); return }
        top.stopEditing()
        panes[i].close()
        panes.remove(at: i)
        if i < front || front == panes.count { front -= 1 }
        if pane.isUnread { pane.go(pane.folder) }
        showPane()
    }

    private func moveTab(_ from: Int, _ to: Int) {
        let moved = panes.remove(at: from), wasFront = pane(at: from, moved)
        panes.insert(moved, at: to)
        front = panes.firstIndex { $0 === wasFront } ?? 0
        updateTabs()
    }
    private func pane(at removed: Int, _ moved: Pane) -> Pane { removed == front ? moved : panes[front > removed ? front - 1 : front] }

    // MARK: Order and view

    func sort(by key: Sort.Key) {
        var sort = pane.shown.sort
        if sort.key == key { sort.reversed.toggle() } else {
            sort.key = key
            // Newest and largest first is what one looks for.
            sort.reversed = ![.name, .kind].contains(key)
        }
        set(sort)
    }
    private func set(_ sort: Sort) {
        columns.setSort(sort)
        pane.setSort(sort)
        keepView { $0.sortBy = sort.key; $0.sortReversed = sort.reversed }
        if let c = pane.shown.cursor { active?.reveal(c) }
    }
    func set(_ view: Settings.View) {
        guard pane.view != view else { return }
        keepScroll()
        pane.view = view
        keepView { $0.view = view }
        showPane()
    }

    // MARK: Fields

    private func beginFinding(_ kind: Pane.Finding) {
        isInSidebar = false
        isTypingName = false
        let text = top.editing == .find ? top.typed : pane.finding?.text ?? ""
        top.content.findKind = kind
        if !text.isEmpty { pane.find(kind, text) }
        top.edit(.find, text)
    }

    private func typed(_ field: TopBar.Field, _ text: String) {
        switch field {
        case .find:
            pane.find(top.content.findKind, text)
            if isTypingName, text.isEmpty { leftField(.find, "", .escape); return }
            if top.content.findKind == .filter, let row = pane.shown.row(startingWith: text) { moveTo(row) }
        case .pattern: break
        case .path: offerPaths(text)
        }
    }

    private func leftField(_ field: TopBar.Field, _ text: String, _ how: TopBar.Leaving) {
        suggestions.isHidden = true
        switch field {
        case .path:
            top.stopEditing()
            if how == .enter { open(typed: text) }
        case .find:
            // Nothing is found yet: Return can be pressed again when something is.
            if how == .enter, isNormal, !text.isEmpty, pane.shown.count == 0 { return }
            if how == .escape || text.isEmpty { pane.stopFinding() }
            top.stopEditing()
            if pane.shown.cursor == nil { pane.shown.setCursor(0) }
            showSelection()
            // With the usual keys one Return is enough. In Vim's way the first one only leaves the field.
            if how == .enter, isNormal, !text.isEmpty { run(.open) }
        case .pattern:
            top.stopEditing()
            guard how == .enter, !text.isEmpty else { return }
            pane.shown.select(NameTest(pattern: text))
            showSelection()
            if pane.shown.selectedCount == 0 { say("No name fits “\(text)”") }
        }
    }

    private func offerPaths(_ text: String) {
        let folder = pane.folder, home = app.surroundings.home, isLonger = text.count > lastPath.count
        lastPath = text
        let asked = Paths.expand(text.hasSuffix("/") ? text : Paths.parent(Paths.expand(text, from: folder, home: home)) ?? "/", from: folder, home: home), mayLook = text.isEmpty || app.mayLook(into: asked)
        DispatchQueue.global(qos: .userInitiated).async {
            let all = mayLook ? Paths.completions(of: text, from: folder, home: home) : []
            DispatchQueue.main.async { [weak self] in
                // By now more may have been typed.
                guard let self, self.top.editing == .path, self.lastPath == text else { return }
                self.suggestions.items = all
                self.suggestions.chosen = nil
                self.suggestions.isHidden = all.isEmpty
                self.placeSuggestions()
                if isLonger, let first = all.first { self.top.suggest(first) }
            }
        }
    }
    private var lastPath = ""

    private func placeSuggestions() {
        let box = top.pathRect
        suggestions.frame = CGRect(x: box.minX, y: box.maxY + 4, width: min(box.width, 420), height: suggestions.height)
    }

    /// Up, down and Tab go through the suggested paths.
    private func pathKey(_ selector: Selector) -> Bool {
        let all = suggestions.items
        guard !suggestions.isHidden, !all.isEmpty else { return false }
        let now = suggestions.chosen
        switch selector {
        case #selector(NSResponder.moveDown(_:)): suggestions.chosen = min(all.count - 1, (now ?? -1) + 1)
        case #selector(NSResponder.moveUp(_:)): suggestions.chosen = max(0, (now ?? 1) - 1)
        case #selector(NSResponder.insertTab(_:)):
            let path = all[now ?? 0]
            top.replaceTyped(path)
            offerPaths(path)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            guard let now else { return false }
            leftField(.path, all[now], .enter)
            return true
        default: return false
        }
        top.replaceTyped(all[suggestions.chosen!])
        lastPath = all[suggestions.chosen!]
        return true
    }

    // MARK: Keys

    /// true if the key was used.
    func handle(_ event: NSEvent) -> Bool {
        isKeyHeld = event.isARepeat
        defer { isKeyHeld = false; sideways = 0 }
        let chords = KeyChord.possible(event)
        sideways = BrowserController.sideways(chords)
        isBackwards = chords.first?.modifiers.contains(.shift) == true
        if let until = deafUntil, !chords.contains(where: { $0.key == "escape" || !$0.modifiers.isDisjoint(with: [.command, .control]) }) {
            if DispatchTime.now() < until { ignoreLetters(); return true }
            deafUntil = nil
        }
        if question == nil { acts += 1 }
        return overlayKey(event, chords) ?? fieldKey(event, chords) ?? gridKey(chords) ?? filesKey(event, chords)
    }
    private func command(_ chords: [KeyChord], with modifiers: KeyChord.Modifiers = .command) -> Command? {
        chords.lazy.filter { !$0.modifiers.isDisjoint(with: modifiers) }.compactMap { self.app.keyMap.command(for: [$0]) }.first
    }
    /// A key that belongs to the text that is being written, such as Cmd+Up, which goes to its beginning. It must not come to the menu, where it means the files.
    private func leaveToText(_ event: NSEvent, _ command: Command) -> Bool {
        if command.isOfEditMenu { return false }
        if event.specialKey != nil || event.keyCode == 51 { (window.firstResponder as? NSTextView)?.interpretKeyEvents([event]) }
        return true
    }

    /// Something lies over the window. Nil if nothing does.
    private func overlayKey(_ event: NSEvent, _ chords: [KeyChord]) -> Bool? {
        if let question {
            if let command = command(chords, with: [.command, .control]) {
                if [.quit, .close_window, .stop_change, .pause_change].contains(command) { run(command); return true }
                return question.content.field != nil && command.yieldsToText ? leaveToText(event, command) : true
            }
            return chords.contains(where: question.press)
        }
        if let sheet = renameSheet {
            if chords.contains(where: sheet.press) { return true }
            guard let command = command(chords, with: [.command, .control]) else { return false }
            if [.quit, .close_window].contains(command) { run(command); return true }
            return command.yieldsToText ? leaveToText(event, command) : true
        }
        guard keysView != nil || about != nil || palette != nil || info != nil else { return nil }
        let command = command(chords)
        if let info {
            guard let command else { chords.first.map(info.press); return true }
            if [.undo, .redo, .stop_change, .pause_change].contains(command) { run(command); return true }
        }
        if let palette {
            guard let command else { return false }
            if command.yieldsToText { return leaveToText(event, command) }
            if command == .open_in_tab, palette.openInTab() { return true }
        } else if command == nil, let keysView, let chord = chords.first {
            keysKey(keysView, chord)
            return true
        }
        let isAgain = command != nil && command == palette?.opener || command == .show_info && info != nil
        closeOverlays()
        if let command, !isAgain { run(command) }
        return true
    }

    /// A text is being written. Nil if none is, or if the key means the files.
    private func fieldKey(_ event: NSEvent, _ chords: [KeyChord]) -> Bool? {
        if let field = renaming?.field {
            guard let command = command(chords) else { return false }
            if command.yieldsToText { return leaveToText(event, command) }
            // The new name counts, as after a click somewhere else.
            field.finish()
            run(command)
            return true
        }
        guard let editing = top.editing else { return nil }
        if editing == .find, isNormal, !top.isBusyWithText, !top.typed.isEmpty, let command = command(chords, with: [.command, .control, .shift]) ?? chords.lazy.compactMap({ self.app.keyMap.command(for: [$0]) }).first {
            let ofFiles = isTypingName ? command.isArrow || [.copy_files, .cut_files, .trash].contains(command)
                : [.up, .down, .page_up, .page_down, .select_up, .select_down, .copy_files, .cut_files].contains(command)
            if ofFiles { top.stopEditing(); run(command); return true }
        }
        guard let command = command(chords) ?? chords.lazy.filter({ $0.key.count > 1 && $0.key.first == "f" && $0.key != "forwarddelete" }).compactMap({ self.app.keyMap.command(for: [$0]) }).first else { return false }
        if command.yieldsToText { return leaveToText(event, command) }
        if ![.filter, .search, .edit_path, .select_pattern].contains(command) { top.stopEditing(); suggestions.isHidden = true }
        run(command)
        return true
    }

    private func filesKey(_ event: NSEvent, _ chords: [KeyChord]) -> Bool {
        unsay()
        if let jumped, DispatchTime.now() < jumped.until, chords.contains(KeyChord("space")!) { jump(" "); return true }
        if let own = app.ownCommands.first(where: { $0.key.map(chords.contains) == true }) { run(own); return true }
        switch reader.press(chords, app.keyMap) {
        case .command(let command):
            showStatus()
            // There it opens, also where it changes the name of a file.
            run(isInSidebar && chords.contains { $0.key == "return" } ? .open : command)
            return true
        case .waiting, .dropped:
            showStatus()
            return true
        case .unknown:
            let isText = event.modifierFlags.isDisjoint(with: [.command, .control])
            if isText, isNormal { typeName(event, chords) }
            // A letter without a meaning does nothing, without the sound macOS makes for it.
            return isText
        }
    }

    var isNormal: Bool { look.settings.keyStyle == .normal }
    /// The text came from letters typed among the files, not into a field that was asked for.
    private var isTypingName = false
    /// The field gets the key itself, so that accents and other scripts are put together as everywhere.
    private func typeName(_ event: NSEvent, _ chords: [KeyChord]) {
        let written = event.characters ?? "", text = pane.finding?.text ?? "", isBack = chords == [KeyChord("backspace")!]
        guard isBack ? !text.isEmpty : written.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value != 127 && !(0xF700...0xF8FF).contains($0.value) }) else { return }
        if look.settings.typing == .jump, pane.finding == nil { return jump(written) }
        beginFinding(pane.finding?.kind ?? (look.settings.typing == .search ? .search : .filter))
        isTypingName = true
        top.edit(.find, text, selectAll: false)
        (window.firstResponder as? NSTextView)?.interpretKeyEvents([event])
    }

    /// What was typed to jump to a name, and until when more letters belong to it.
    var jumped: (text: String, until: DispatchTime)?
    private func jump(_ written: String) {
        let text = (jumped.flatMap { DispatchTime.now() < $0.until ? $0.text : nil } ?? "") + written
        jumped = (text, .now() + app.outside.typingTime)
        if let row = pane.shown.row(startingWith: text) { moveTo(row) } else { say("Nothing here begins with “\(text)”") }
    }

    func closeOverlays() {
        keysView?.removeFromSuperview()
        about?.removeFromSuperview()
        palette?.removeFromSuperview()
        renameSheet?.removeFromSuperview()
        info?.stop()
        info?.removeFromSuperview()
        if palette != nil || renameSheet != nil { window.makeFirstResponder(nil) }
        (keysView, about, palette, renameSheet, info) = (nil, nil, nil, nil, nil)
    }
    func show(_ view: InfoView) {
        closeOverlays()
        top.stopEditing()
        view.onClose = { [weak self] in self?.closeOverlays() }
        root.addSubview(view)
        info = view
        view.frame = root.bounds
    }

    private func showAbout() {
        closeOverlays()
        top.stopEditing()
        let view = AboutView(look, app.outside)
        view.onClose = { [weak self] in self?.closeOverlays() }
        root.addSubview(view)
        about = view
        view.frame = root.bounds
    }

    /// A list that is found by typing, over the window.
    func show(_ list: ChoiceView) {
        closeOverlays()
        top.stopEditing()
        list.onClose = { [weak self] in self?.closeOverlays() }
        root.addSubview(list)
        palette = list
        list.frame = root.bounds
        list.takeKeys()
    }

    private func keysKey(_ view: KeysView, _ chord: KeyChord) {
        switch app.keyMap.command(for: [chord]) {
        case .down: view.scrollBy(0.2)
        case .up: view.scrollBy(-0.2)
        case .half_page_down, .page_down, .quick_preview: view.scrollBy(0.8)
        case .half_page_up, .page_up: view.scrollBy(-0.8)
        default: closeOverlays()
        }
    }
    // MARK: Commands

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
            if pane.view != .list { say("Folders open inside the list only") } else if !pane.canUnfold(row) { say("Only a folder can be opened in the list") } else { pane.unfold(row) }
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
            if showsPreview, !room.preview { say("The window is too narrow for the preview; \(app.keyMap.keys(for: .quick_preview).first?.symbols ?? "the quick preview") shows a large one") }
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
            say(show ? "Hidden files are shown" : "Hidden files are left out")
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
        case .reopen_tab: if let last = app.closedTabs.popLast() { openTab(last.folder, inFront: true, visit: last) }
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
            guard !paths.isEmpty else { return }
            changes.setCut(nil)
            app.outside.copyFiles(paths)
            say(paths.count == 1 ? "Copied “\(Paths.name(paths[0]))”" : "Copied \(Wording.grouped(paths.count)) items")
        case .copy_path: copy(pane.chosenPaths.isEmpty ? [pane.folder] : pane.chosenPaths, "path")
        case .copy_name: copy(pane.chosenPaths.map(Paths.name), "name")
        case .pin_folder: if let folder = folderHere() ?? (isInSidebar ? nil : pane.folder) { togglePin(folder) }
        case .compress, .compress_as, .extract, .extract_to: archive(command)
        case .rename_many, .folder_with_selection, .make_alias, .make_link, .put_back, .empty_trash, .go_trash: tidy(command)
        case .show_info, .share, .edit_tags, .folder_sizes, .connect_server, .eject, .go_applications: extra(command)
        case .view_grid, .group_none, .group_kind, .group_changed, .group_size, .two_panes, .copy_to_other, .move_to_other, .recent_places: arrange(command)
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
    private func moved() {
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
    private func clear() {
        if quickLook.isOpen { quickLook.close() } else if pane.measuring != nil { run(.stop_change) } else if isInSidebar { leaveSidebar() } else if pane.moving == .range { pane.moving = .plain; showSelection() }
        else if pane.shown.selectedCount > 1 || pane.moving == .marks { pane.moving = .plain; pane.shown.setCursor(pane.shown.cursor); showSelection() }
        else if pane.finding != nil { pane.stopFinding(); top.stopEditing() }
        else if let c = pane.shown.cursor, !pane.shown.isSelected(c) { pane.shown.setCursor(c); showSelection() }
    }

    /// The folder under the cursor, for "open in a new tab".
    private func folderHere() -> String? {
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
        root.addSubview(view)
        keysView = view
        view.frame = root.bounds
    }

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
    private var showsImages = false
    private func foldImages() {
        showsImages.toggle()
        updatePlaces()
    }
    private func moveInSidebar(_ step: Int) {
        guard !sidebar.rows.isEmpty else { return }
        sidebar.cursor = min(sidebar.rows.count - 1, max(0, (sidebar.cursor ?? 0) + step))
    }
    private func openSidebarRow() {
        guard let i = sidebar.cursor, sidebar.rows.indices.contains(i) else { return }
        guard sidebar.rows[i].isFolder else { return foldImages() }
        leaveSidebar()
        go(sidebar.rows[i].place.path)
    }
    private func leaveSidebar() {
        isInSidebar = false
        sidebar.cursor = nil
        showSelection()
    }
    func togglePin(_ folder: String) {
        let was = app.pins.places(home: app.surroundings.home).contains { $0.path == folder }
        if app.togglePin(folder) { say(was ? "“\(Paths.name(folder))” is no longer pinned" : "“\(Paths.name(folder))” is pinned") } else { say("The file with the pins can't be written") }
    }

    // MARK: Mouse in the rows

    private func leaveOtherAreas() {
        acts += 1
        top.stopEditing()
        suggestions.isHidden = true
        if isInSidebar { isInSidebar = false; sidebar.cursor = nil }
        unsay()
    }
    /// A column that isn't the tab's own folder becomes it.
    private func other(_ view: RowsView) -> String? {
        turn(to: view)
        return view === list || view === grid || view === columns.active ? nil : columns.path(of: view)
    }

    func rows(_ view: RowsView, pressed row: Int, _ modifiers: NSEvent.ModifierFlags) {
        turn(to: view)
        leaveOtherAreas()
        if let folder = other(view) { go(folder, item: view.model.name(row)); return }
        let shown = pane.shown
        pane.moving = .plain
        if modifiers.contains(.shift) { shown.setCursor(row, extending: true) } else if modifiers.contains(.command) { shown.toggle(row) } else if !shown.isSelected(row) { shown.setCursor(row) }
        showSelection()
    }
    func rows(_ view: RowsView, released row: Int, _ modifiers: NSEvent.ModifierFlags) {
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

    private func popUp(_ menu: NSMenu) {
        guard let view = active else { return }
        let r = pane.shown.cursor.map(view.rect) ?? .zero
        app.outside.popUp(menu, at: NSPoint(x: r.minX + 60, y: r.maxY), in: view)
    }

    // MARK: Window

    func windowDidResize(_ notification: Notification) { app.rememberFrame(window) }
    func windowDidMove(_ notification: Notification) { app.rememberFrame(window) }
    func windowDidExitFullScreen(_ notification: Notification) { window.placeButtons() }
    func windowDidBecomeKey(_ notification: Notification) {
        // On network disks macOS doesn't tell of changes, so look again when the window comes back.
        pane.refresh()
        pane.beside?.refresh()
        app.readDisks()
    }
    /// The first time a copy is still going on, the window only says so.
    func windowShouldClose(_ sender: NSWindow) -> Bool { changes.job(of: self) == nil || app.mayEnd() }
    func windowWillClose(_ notification: Notification) {
        isClosed = true
        spring.stop()
        changes.stop(self)
        dropQuestions()
        saidTimer?.invalidate()
        previewLoader.cancel()
        app.closed(self)
        panes.forEach { $0.close() }
        area.remove()
        otherArea?.remove()
        sidebar.leave()
        app.forgetArchives()
    }
}
