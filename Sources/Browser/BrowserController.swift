import AppKit
import BrowserCore
import FileWorker

/// One window: its tabs, its views, and what every command does in it.
@MainActor final class BrowserController: NSObject, NSWindowDelegate, PaneOwner, RowsOwner {
    unowned let app: App
    let window: BrowserWindow
    var panes: [Pane] = []
    var front = 0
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
    let suggestions: SuggestionsView
    let grip = GripView()
    var keysView: KeysView?
    var palette: ChoiceView?
    var about: AboutView?
    var info: InfoView?
    var renameSheet: RenameView?
    var isLookingUp = false
    let quickLook = QuickLook()
    private(set) lazy var spring = Spring(self)
    private let previewLoader = PreviewLoader()

    /// This window's own; new windows begin with what was chosen last.
    var showsSidebar: Bool
    var showsPreview: Bool
    var isInSidebar = false { didSet { if !isInSidebar { sidebar.cursor = nil } } }
    /// The key that is being handled comes from macOS repeating it.
    var isKeyHeld = false
    var question: QuestionView?
    /// The field that had the keys before a question came, and what was selected in it.
    var interrupted: (field: NSTextField, selection: NSRange)?
    /// Questions that came while another one was open or a name was being typed.
    var waiting: [QuestionView.Content] = []
    /// Goes up with everything the user does here.
    var acts = 0
    /// Until then letters are dropped, because they were meant for something that is gone.
    var deafUntil: DispatchTime?
    func ignoreLetters() { deafUntil = .now() + app.outside.patience }
    /// The name that is being changed in its row, with the row's name and path.
    var renaming: (field: NameField, name: String, path: String)?
    /// A selected row pressed with Command: it is taken out when the button is let go, unless it was dragged.
    var toDeselect: Int?
    private(set) var isClosed = false
    var reader = KeyReader()
    /// -1 or 1 while the key that is being handled points left or right.
    var sideways = 0
    /// Shift+Tab goes round the other way.
    var isBackwards = false
    /// What was asked about the items that are dragged, for pinning.
    var draggedFolders: (paths: [String], areAll: Bool)?
    var said: String?
    /// Files that another program has promised and still writes.
    var awaited = 0 { didSet { showStatus() } }
    private var saidTimer: Timer?
    var lastPath = ""
    /// The text came from letters typed among the files, not into a field that was asked for.
    var isTypingName = false
    /// What was typed to jump to a name, and until when more letters belong to it.
    var jumped: (text: String, until: DispatchTime)?
    var showsImages = false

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
        top.run = { [weak self] in self?.takeName(); self?.run($0) }
        top.onCrumb = { [weak self] path in self?.takeName(); self?.go(path) }
        top.onCrumbTab = { [weak self] in self?.takeName(); self?.openTab($0) }
        top.onText = { [weak self] in self?.typed($0, $1) }
        top.onLeave = { [weak self] in self?.leftField($0, $1, $2) }
        top.onPathKey = { [weak self] in self?.pathKey($0) ?? false }
        suggestions.onChoose = { [weak self] in self?.leftField(.path, $0, .enter) }
        sidebar.onOpen = { [weak self] in self?.takeName(); self?.isInSidebar = false; self?.go($0.path) }
        sidebar.onOpenTab = { [weak self] in self?.takeName(); self?.openTab($0.path) }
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
        tabs.onSelect = { [weak self] in self?.takeName(); self?.selectTab($0) }
        tabs.onClose = { [weak self] in self?.takeName(); self?.closeTab($0) }
        tabs.onNew = { [weak self] in self?.takeName(); self?.run(.new_tab) }
        tabs.onAway = { [weak self] i in self.map { me in i.map { me.say(me.panes.count > 1 ? "Release to move “\(me.panes[$0].title)” to a new window" : "Release over another window to move the tab there") } ?? me.unsay() } }
        tabs.onLetGo = { [weak self] in self?.letGo($0, at: $1) }
        tabs.onMove = { [weak self] in self?.moveTab($0, $1) }
        preview.onResize = { [weak app] width in app?.change { $0.previewWidth = width } }
        grip.onDrag = { [weak app] x in app?.change { $0.sidebarWidth = min(400, max(140, Double(x))) } }
        quickLook.onKey = { [weak self] in self?.handle($0) ?? false }
    }

    // MARK: Layout

    /// Too narrow for everything: first the preview goes, then the sidebar.
    var room: (sidebar: Bool, preview: Bool) {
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

    /// After a change of the settings or the colours. `keepsSheets`: only the colours are new.
    func apply(_ before: Settings, keepsSheets: Bool = false) {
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
        // What is open with things typed into it stays if it only has to wear other colours.
        if keepsSheets { colourOverlays() } else { closeOverlays() }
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
        if before != (message.content == nil) || area.mustPlace(pane) { layout() }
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
                return .init(symbol: "lock", title: "Full Disk Access is needed to show the Trash", text: "Turn it on for \(Product.name) in System Settings,\nunder Privacy & Security, then reopen the app.", button: "Try Again")
            }
            return .init(symbol: "lock", title: "This folder can't be opened", text: "You don't have permission to view it.", button: "Try Again")
        case .failed(.missing) where pane.folder == Trash.inHome(app.surroundings.home): return .init(symbol: "trash", title: "The Trash is empty")
        case .failed(.missing), .failed(.notAFolder): return .init(symbol: "questionmark.folder", title: "This folder doesn't exist", button: "Try Again")
        case .failed(.archive(let path, nil)): return .init(symbol: "lock", title: "“\(Paths.name(path))” is password-protected", text: "The password is needed even to list its contents.", button: "Extract")
        case .failed(.archive(let path, let why?)): return .init(symbol: "exclamationmark.triangle", title: "“\(Paths.name(path))” can't be opened", text: why.prefix(1).uppercased() + why.dropFirst(), button: "Try Again")
        case .failed(let error):
            let reason = if case .other(let n) = error { String(cString: strerror(n)) } else { "" }
            return .init(symbol: "exclamationmark.triangle", title: "This folder can't be read", text: reason, button: "Try Again")
        case .reading: return nil
        case .ready: break
        }
        guard pane.shown.count == 0 else { return nil }
        if let finding = pane.finding, !finding.text.isEmpty {
            if pane.isSearching { return nil }
            if pane.archive != nil, Query(finding.text).needsFiles { return .init(symbol: "magnifyingglass", title: "Only names can be searched in an archive", text: "Extract it to search tags and file contents.") }
            return .init(symbol: "magnifyingglass", title: "No results for “\(finding.text)”", text: finding.kind == .filter ? "in this folder" : "in this folder and its subfolders" + (pane.searchLeftOut.isEmpty ? "" : ",\n\(leftOut(pane)) not included, because you haven't opened them yet"),
                         button: finding.kind == .filter ? "Search Subfolders" : nil)
        }
        // In columns an empty folder is just an empty column.
        guard pane.view != .columns || pane.model.count > 0 else { return nil }
        let hidden = pane.model.hiddenCount, all = pane.model.listing
        // The notes that macOS keeps there are not something that was thrown away.
        if Trash.holds(pane.folder, home: app.surroundings.home), all.entries.indices.allSatisfy({ all.name($0) == ".DS_Store" }) {
            return .init(symbol: "trash", title: "The Trash is empty")
        }
        return .init(symbol: "folder", title: "Folder Is Empty", text: hidden > 0 ? "\(Wording.count(hidden, "hidden item")) here" : "", button: hidden > 0 ? "Show Hidden Files" : nil)
    }

    func leftOut(_ pane: Pane) -> String { pane.searchLeftOut.prefix(3).map(Paths.name).joined(separator: ", ") + (pane.searchLeftOut.count > 3 ? " and others" : "") }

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
            content.begun = reader.begun.spelled
            content.keys = app.keyMap.continuations(of: reader.begun).map { ($0.keys, $0.command.title) }
        } else if let job = changes.job(of: self), let first = changes.jobs.first, job !== first {
            content.left = "\(job.title) is waiting for: \(first.title)"
        } else if let job = changes.job(of: self), seconds(since: job.began) > 0.4 || job.isPaused {
            let next = changes.jobs.dropFirst().first { $0.window === self }
            content.left = (job.isPaused ? "Paused: " : next.map { "Next: \($0.title)  ·  Now: " } ?? "") + job.title + (job.progress.map { $0.name.isEmpty ? "" : "  ·  " + $0.name } ?? "")
            content.progress = job.progress?.part ?? -1
            content.pause = job.isPaused
            content.pace = changes.pace(of: job) ?? ""
            content.waiting = changes.jobs.count - 1
        } else if awaited > 0 {
            content.left = "Waiting for \(awaited == 1 ? "a file" : "\(awaited) files") from the other app…"
            content.progress = -1
        } else if let measuring = pane.measuring {
            content.left = "Calculating folder sizes" + (measuring.bytes > 0 ? ", \(look.settings.wording.size(measuring.bytes)) so far" : "")
            content.progress = -1
        } else if let warning = app.warning {
            content.left = warning
            content.isWarning = true
        } else {
            var parts: [String] = []
            if let finding = pane.finding, !finding.text.isEmpty {
                if finding.kind == .filter { parts.append("\(Wording.grouped(shown.count)) of \(Wording.count(pane.model.listing.count - pane.model.hiddenCount, "item"))") } else {
                    parts.append("\(Wording.grouped(shown.count)) found" + (pane.isSearching ? ", searching…" : pane.searchReachedLimit ? "; result limit reached" : pane.searchLeftOut.isEmpty ? "" : ", not searched: " + leftOut(pane)))
                }
            } else if pane.state == .reading { parts.append("Loading…") } else if pane.state == .ready { parts.append(Wording.count(shown.count, "item")) }
            if shown.selectedCount > 0 {
                parts.append("\(Wording.grouped(shown.selectedCount)) selected")
                let size = shown.selectedSize
                if size > 0 { parts.append(look.settings.wording.size(size)) }
            }
            if pane.moving != .plain { parts.append(pane.moving == .range ? "Selection mode: move to select, V to end" : "S selects, Esc to end") }
            content.left = parts.joined(separator: "  ·  ")
        }
        // What is said for a moment is seen also while something is being copied.
        if let said, reader.begun.isEmpty { (content.left, content.isWarning) = (said, false) }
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
    func unsay() {
        guard said != nil else { return }
        said = nil
        saidTimer?.invalidate()
        showStatus()
    }

    // MARK: Preview

    func showPreview() {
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
        let asked = Paths.expand(typed, from: pane.folder, home: app.surroundings.home)
        // Even asking what a path is can take long on a network disk.
        DispatchQueue.global(qos: .userInitiated).async {
            let what = AskDisk.what(asked), isFile = what == .file, path = what == .nothing ? asked : AskDisk.written(asked)
            DispatchQueue.main.async { [weak self] in
                if isFile, let folder = Paths.parent(path) { self?.go(folder, item: Paths.name(path)) } else { self?.go(path) }
            }
        }
    }

    func enter(_ row: Int, evenOthers: Bool = false) {
        let entry = pane.shown.entry(row)
        guard opensHere(pane.shown, row) || evenOthers && (entry.flags.contains(.package) || entry.isReadableFile) else { return }
        // An archive in an archive has to come out first.
        if pane.archive != nil, !entry.opensAsFolder { return sayTakeOut() }
        go(pane.path(row))
    }
    /// Folders, and archives as if they were folders.
    func opensHere(_ model: FolderModel, _ row: Int) -> Bool {
        let entry = model.entry(row)
        return entry.opensAsFolder || model.listing.archive == nil && Inside.opens(model.listing.fileExtension(Int(model.rows[row])), entry)
    }

    /// Folders open here, files with their program.
    func openChosen() {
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
        if count > 30 { say("Can't open \(Wording.grouped(count)) items at once. The limit is 30") }
        return count > 30
    }
    func openFile(_ path: String, _ entry: Entry, with program: URL? = nil) {
        guard !isInArchive(path) else { return sayTakeOut() }
        let name = Paths.name(path), url = URL(fileURLWithPath: path, isDirectory: entry.opensAsFolder || entry.flags.contains(.package))
        if entry.flags.contains(.brokenLink) { return say("The original of “\(name)” can't be found") }
        if entry.flags.contains(.special) { return say("“\(name)” can't be opened") }
        app.opened(path)
        let done: @Sendable (NSRunningApplication?, Error?) -> Void = { _, error in
            guard error != nil else { return }
            DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.say("No app could open “\(name)”") } }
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
        guard panes.count < 32 else { return say("The limit is 32 tabs") }
        let new = Pane(folder, app.settings, home: app.surroundings.home)
        new.view = pane.view
        new.owner = self
        new.folderView = { [weak app] in app?.folderView($0) }
        new.opener = pane
        // Behind those that were opened from the same tab, so several stand in the order in which they were opened.
        let i = inFront == true ? front + 1 : panes[(front + 1)...].firstIndex { $0.opener !== pane } ?? panes.count
        panes.insert(new, at: i)
        new.go(folder, item: visit?.item)
        if inFront ?? look.settings.newTabInFront { selectTab(i) } else { updateTabs(); layout() }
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
        let isBehind = i != front
        panes[i].close()
        panes.remove(at: i)
        if i < front || front == panes.count { front -= 1 }
        // The list in front stays as it is scrolled.
        if isBehind { updateTabs(); return layout() }
        if pane.isUnread { pane.go(pane.folder) }
        showPane()
    }

    private func moveTab(_ from: Int, _ to: Int) {
        let moved = panes.remove(at: from), wasFront = pane(at: from, moved)
        panes.insert(moved, at: to)
        front = panes.firstIndex { $0 === wasFront } ?? 0
        updateTabs()
    }
    func pane(at removed: Int, _ moved: Pane) -> Pane { removed == front ? moved : panes[front > removed ? front - 1 : front] }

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
    func set(_ sort: Sort) {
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
    func windowShouldClose(_ sender: NSWindow) -> Bool { app.mayEnd(self) }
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
