import AppKit
import BrowserCore

/// Folders side by side. The tab's own folder is one column; the folders above it stand at the left,
/// and a folder under the cursor shows what is inside at the right.
@MainActor final class ColumnsView: NSView {
    private struct Column { let path: String, rows: RowsView }

    weak var owner: RowsOwner?
    private var look: Look
    private let home: String
    private let scroll = NSScrollView()
    private let content = ColumnsContent()
    private var columns: [Column] = []
    var shownRows: [RowsView] { columns.map(\.rows) }
    /// Readings on the way, by folder.
    private var readings: [String: StopSign] = [:]
    private weak var pane: Pane?
    private var watcher: FolderWatcher?
    private var watched: [String] = []
    /// About as wide as each column shall be.
    var width: CGFloat { didSet { if width != oldValue { place() } } }
    /// As wide as they are: the columns fill the window, so that no strip is left over. While one is dragged it follows the pointer.
    var shownWidth: CGFloat {
        let all = scroll.contentSize.width
        guard all > 0, !content.isDragging else { return width }
        return all / max(1, min((all / width).rounded(), (all / 120).rounded(.down)))
    }

    init(_ look: Look, home: String) {
        self.look = look
        self.home = home
        width = look.settings.millerWidth
        super.init(frame: .zero)
        scroll.documentView = content
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.verticalScrollElasticity = .none
        scroll.automaticallyAdjustsContentInsets = false
        content.look = look
        content.onDragged = { [weak self] in self?.place() }
        addSubview(scroll)
    }
    required init?(coder: NSCoder) { nil }
    func leave() {
        columns.forEach { $0.rows.leave() }
        removeFromSuperview()
    }
    override var isFlipped: Bool { true }

    var onResize: (Double) -> Void {
        get { content.onResize }
        set { content.onResize = newValue }
    }

    func apply(_ look: Look) {
        self.look = look
        content.look = look
        width = look.settings.millerWidth
        columns.forEach { $0.rows.look = look }
        place()
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        scroll.frame = bounds
        place()
    }

    /// The column the keys act on.
    var active: RowsView? { columns.first { $0.path == pane?.folder }?.rows }
    var shownFolders: [String] { columns.map(\.path) }
    func rows(of path: String) -> RowsView? { columns.first { $0.path == path }?.rows }
    func path(of rows: RowsView) -> String? { columns.first { $0.rows === rows }?.path }
    /// A reading that is already on the screen, so that going there takes no time.
    func model(of path: String) -> FolderModel? { columns.first { $0.path == path }.flatMap { $0.rows.model === finds ? nil : $0.rows.model } }
    /// The finds of a search stand in the column of their folder, but they are not what is in it.
    private weak var finds: FolderModel?
    /// Whether a folder may be read before the user goes there.
    func redraw() { columns.forEach { $0.rows.needsDisplay = true } }
    var iconFromMac: (RowsView, Int) -> CGImage? = { _, _ in nil }
    func folder(of rows: RowsView) -> String? { columns.first { $0.rows === rows }?.path }
    var mayLook: (String) -> Bool = { _ in true }

    /// The folders from Home, or from the disk, down to the one the tab is in.
    private func trail(to folder: String) -> [String] {
        look.settings.millerParents ? Paths.crumbs(folder, home: home).map(\.path) : [folder]
    }

    // MARK: Showing a tab

    /// Brings the columns in line with the tab. Columns that stay are not touched, so nothing blinks.
    func show(_ pane: Pane, isActive: Bool) {
        // The cursor and the selection of another tab are its own; what it leaves here is a copy.
        if let old = self.pane, old !== pane { for c in columns where c.rows.model === old.model { c.rows.model = old.model.copy() } }
        self.pane = pane
        defer { finds = pane.found }
        let trail = trail(to: pane.folder)
        let peek = pane.found == nil ? peekPath(pane) : nil
        var wanted: [(path: String, model: FolderModel?)] = trail.dropLast().map { ($0, model(of: $0)) }
        wanted.append((pane.folder, pane.shown))
        if let peek { wanted.append((peek, model(of: peek))) }

        var next: [Column] = []
        for (i, (path, model)) in wanted.enumerated() {
            guard let model else { read(path); continue }
            let part: RowsView.Part = path == pane.folder ? .column : i < trail.count ? .trail : .peek
            let rows = columns.first { $0.path == path }?.rows ?? RowsView(look, part, model)
            rows.dots.folder = path
            rows.asked.folder = path
            if rows.model !== model { rows.model = model }
            rows.part = part
            rows.isActive = isActive && part == .column
            rows.owner = owner
            if rows.iconFromMac == nil { rows.iconFromMac = { [weak self, weak rows] row in rows.flatMap { self?.iconFromMac($0, row) } } }
            rows.spokenName = "Items in \(Paths.name(path))"
            if part == .trail { mark(Paths.name(trail[i + 1]), in: rows) }
            if part == .peek, model.cursor != nil { model.setCursor(nil) }
            next.append(Column(path: path, rows: rows))
        }
        // While the next folder is being read, the one before it stays instead of leaving a gap.
        if let peek, !next.contains(where: { $0.path == peek }), let old = columns.last, old.rows.part == .peek, !next.contains(where: { $0.path == old.path }) { next.append(old) }
        for old in columns where !next.contains(where: { $0.rows === old.rows }) { old.rows.leave() }
        let added = next.filter { $0.rows.scroll.superview == nil }
        columns = next
        added.forEach { content.addSubview($0.rows.scroll) }
        place()
        for column in added { column.rows.model.cursor.map(column.rows.reveal) }
        columns.forEach { $0.rows.needsDisplay = true }
        watch()
    }

    private func peekPath(_ pane: Pane) -> String? {
        guard let row = pane.model.cursor, pane.model.selectedCount <= 1, pane.model.entry(row).opensAsFolder else { return nil }
        let path = pane.path(row)
        // Nobody knows where a link leads before asking the disk; it may be a place of the user's.
        return mayLook(path) && !pane.model.entry(row).flags.contains(.link) ? path : nil
    }

    private func mark(_ name: String, in rows: RowsView) {
        guard let row = rows.model.row(named: name), rows.model.cursor != row || !rows.model.isSelected(row) else { return }
        rows.model.setCursor(row)
        rows.reveal(row)
    }

    private func read(_ path: String) {
        guard let pane else { return }
        for (other, stop) in readings where other != path && !trail(to: pane.folder).contains(other) { stop.raise(); readings[other] = nil }
        guard readings[path] == nil else { return }
        let sort = pane.model.sort
        readings[path] = Reading.start(path, sort) { [weak self] result in
            guard let self else { return }
            self.readings[path] = nil
            // By now another tab may be in front; `show` keeps what it needs.
            guard let pane = self.pane else { return }
            let model = FolderModel(sort: pane.model.sort, showHidden: pane.model.showHidden)
            if case .success(let new) = result { model.replace(new.listing, order: model.sort == sort ? new.order : nil) }
            // One place for everything on show; `show` finds it there.
            self.columns.removeAll { $0.path == path }
            self.columns.append(Column(path: path, rows: RowsView(self.look, .peek, model)))
            self.show(pane, isActive: self.columns.first { $0.path == pane.folder }?.rows.isActive ?? true)
        }
    }

    // MARK: Order, hidden files and changes on the disk

    func setSort(_ sort: Sort) { for c in columns where c.path != pane?.folder { c.rows.model.setSort(sort); c.rows.relayout() } }
    func setShowHidden(_ show: Bool) { for c in columns where c.path != pane?.folder { c.rows.model.setShowHidden(show); c.rows.relayout() } }

    private func watch() {
        let paths = columns.map(\.path).filter { $0 != pane?.folder }.sorted()
        guard paths != watched else { return }
        watched = paths
        watcher = paths.isEmpty ? nil : FolderWatcher(paths) { [weak self] in MainActor.assumeIsolated { self?.readAgain() } }
    }

    private func readAgain() {
        for column in columns where column.path != pane?.folder {
            Reading.start(column.path, column.rows.model.sort) { [weak self] result in
                guard let self, self.columns.contains(where: { $0.rows === column.rows }) else { return }
                column.rows.dots.lookAgain()
                guard case .success(let new) = result, new.listing != column.rows.model.listing else { return }
                column.rows.model.replace(new.listing, order: new.order)
                column.rows.relayout()
            }
        }
    }

    // MARK: Places

    private func place() {
        let height = scroll.contentSize.height, width = shownWidth
        for (i, column) in columns.enumerated() {
            let frame = CGRect(x: CGFloat(i) * width, y: 0, width: width - 1, height: height)
            if column.rows.scroll.frame != frame { column.rows.scroll.frame = frame }
            column.rows.relayout()
        }
        content.width = width
        content.count = columns.count
        let size = NSSize(width: max(scroll.contentSize.width, CGFloat(columns.count) * width), height: height)
        if content.frame.size != size { content.setFrameSize(size) }
        content.needsDisplay = true
        revealActive()
    }

    /// The column one is in is on the screen, and the one after it if there is room. A column always begins at the
    /// left edge, because the right half of a column says nothing.
    private func revealActive() {
        let width = shownWidth
        guard let i = columns.firstIndex(where: { $0.path == pane?.folder }), width > 0 else { return }
        let view = scroll.contentView.bounds, last = min(columns.count - 1, i + 1)
        var first = (view.minX / width).rounded()
        if CGFloat(last + 1) * width > first * width + view.width + 1 { first = ((CGFloat(last + 1) * width - view.width) / width).advanced(by: -0.01).rounded(.up) }
        first = max(0, min(first, CGFloat(i)))
        // Room at the right for the last step, so that it can begin at the left edge, too.
        let wide = max(CGFloat(columns.count) * width, first * width + view.width)
        if content.frame.width != wide { content.setFrameSize(NSSize(width: wide, height: content.frame.height)) }
        guard abs(first * width - view.minX) > 0.5 else { return }
        scroll.contentView.scroll(to: NSPoint(x: first * width, y: 0))
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}

/// The lines between the columns; a drag on one makes all columns wider.
@MainActor private final class ColumnsContent: NSView {
    var look: Look? { didSet { needsDisplay = true } }
    var width: CGFloat = 200 { didSet { if width != oldValue { window?.invalidateCursorRects(for: self) } } }
    var count = 0
    var onResize: (Double) -> Void = { _ in }
    var onDragged: () -> Void = {}
    private var dragged: Int?
    var isDragging: Bool { dragged != nil }
    override var isFlipped: Bool { true }

    override func draw(_ dirty: NSRect) {
        guard let look, let p = Painter(look) else { return }
        // Where the last column ends at the edge, the preview has a line of its own.
        for i in 1..<max(2, count + 1) where CGFloat(i) * width < bounds.width - 2 { p.fill(CGRect(x: CGFloat(i) * width - 1, y: 0, width: 1, height: bounds.height), .line) }
    }
    private func line(_ i: Int) -> CGRect { CGRect(x: CGFloat(i) * width - 4, y: 0, width: 7, height: bounds.height) }
    override func resetCursorRects() { for i in 1..<max(2, count + 1) { addCursorRect(line(i), cursor: .resizeLeftRight) } }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        return (1..<max(2, count + 1)).contains { line($0).contains(p) } ? self : super.hitTest(point)
    }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        dragged = (1..<max(2, count + 1)).first { line($0).contains(p) }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let dragged else { return }
        onResize(Double(min(800, max(120, convert(event.locationInWindow, from: nil).x / CGFloat(dragged)))))
    }
    override func mouseUp(with event: NSEvent) {
        guard dragged != nil else { return }
        dragged = nil
        onDragged()
    }
}
