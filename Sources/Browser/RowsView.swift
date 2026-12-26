import AppKit
import BrowserCore

@MainActor protocol RowsOwner: AnyObject {
    func rows(_ view: RowsView, pressed row: Int, _ modifiers: NSEvent.ModifierFlags)
    /// The press ended on the same row without a drag.
    func rows(_ view: RowsView, released row: Int, _ modifiers: NSEvent.ModifierFlags)
    func rows(_ view: RowsView, opened row: Int)
    func rows(_ view: RowsView, middleClicked row: Int)
    /// The small arrow in front of a folder was pressed.
    func rows(_ view: RowsView, unfolds row: Int)
    func canUnfold(_ view: RowsView, _ row: Int) -> Bool
    func isUnfolded(_ view: RowsView, _ row: Int) -> Bool
    /// A drag over free space; nil when nothing is under it.
    func rows(_ view: RowsView, dragged over: IndexSet)
    func rows(_ view: RowsView, menuFor row: Int?) -> NSMenu?
    /// A screen reader asks for the menu, without a place for it.
    func rows(_ view: RowsView, showsMenuFor row: Int?)
    /// The pressed row is dragged away.
    func rows(_ view: RowsView, drag row: Int, _ event: NSEvent)
    func rows(_ view: RowsView, dragOver row: Int?, _ info: NSDraggingInfo) -> NSDragOperation
    func rowsDragLeft()
    func rows(_ view: RowsView, dropAt row: Int?, _ info: NSDraggingInfo) -> Bool
    func rows(_ view: RowsView, draggedToTrash paths: [String])
    func isCut(_ view: RowsView, _ row: Int) -> Bool
    /// Other programs may also move what is dragged to them, and not only copy it.
    var dragsMove: Bool { get }
    /// Says which places may be read without a question of macOS.
    var placesToLook: @Sendable (String) -> Bool { get }
}

/// Where the parts of a row stand, for the list and for its headings.
@MainActor struct RowLayout {
    enum Content: Equatable { case place, column(Settings.Column) }
    static let inset: CGFloat = 8
    static let gap: CGFloat = 14
    /// The room for the small arrow in front of a folder, and how far each folder that is open moves its items to the right.
    static let arrow: CGFloat = 10, step: CGFloat = 18
    var icon: CGRect = .zero
    var name: ClosedRange<CGFloat> = 0...0
    var others: [(content: Content, x: CGFloat, width: CGFloat)] = []

    /// The name gets what is left. If that is too little, columns are left out: first the kind, which the icon tells as well, then from the right.
    init(width: CGFloat, height: CGFloat, iconSize: CGFloat, _ settings: Settings, columns: Bool, places: Bool, arrows: Bool = false) {
        let left = RowLayout.inset + 10 + (arrows ? RowLayout.arrow : 0), right = width - RowLayout.inset - 10
        icon = CGRect(x: left, y: (height - iconSize) / 2, width: iconSize, height: iconSize)
        let start = icon.maxX + 10
        var wanted: [(Content, CGFloat)] = columns ? settings.columns.map { (.column($0), CGFloat(settings.widths[$0] ?? 100)) } : []
        if places {
            wanted.removeAll { $0.0 == .column(.kind) }
            wanted.insert((.place, max(120, (right - start) * 0.32)), at: 0)
        }
        func room() -> CGFloat { right - start - wanted.reduce(0) { $0 + $1.1 + RowLayout.gap } }
        while room() < 170, wanted.count > (places ? 1 : 0) { wanted.remove(at: wanted.firstIndex { $0.0 == .column(.kind) } ?? wanted.count - 1) }
        name = start...(start + max(20, room()))
        var x = name.upperBound + RowLayout.gap
        for (content, width) in wanted {
            others.append((content, x, width))
            x += width + RowLayout.gap
        }
    }
}

/// The rows of one folder, drawn by ourselves: only what is on the screen costs anything.
@MainActor class RowsView: NSView {
    /// The list, the column one is in, a column further left, or the one that only shows what is inside.
    enum Part { case list, column, trail, peek }

    weak var owner: RowsOwner?
    var look: Look { didSet { relayout() } }
    var part: Part { didSet { if part != oldValue { needsDisplay = true } } }
    var model: FolderModel { didSet { relayout() } }
    var showsPlaces = false { didSet { if showsPlaces != oldValue { relayout() } } }
    /// The keys go to this view.
    var isActive = true { didSet { if isActive != oldValue { needsDisplay = true } } }
    let scroll = NSScrollView()
    private(set) var layout: RowLayout
    private var area: CGRect?
    private var areaStart: CGPoint?
    /// A row that is remembered for a moment. The folder can change meanwhile, so it is the item that counts and not the number.
    private struct RowMark {
        private let row: Int, name: String
        private weak var model: FolderModel?
        @MainActor init(_ row: Int, _ model: FolderModel) { (self.row, name, self.model) = (row, model.relativePath(row), model) }
        /// Where it is now, or nil if it is gone.
        @MainActor func row(in model: FolderModel) -> Int? {
            guard model === self.model else { return nil }
            return row < model.count && model.relativePath(row) == name ? row : model.row(named: name)
        }
    }
    private var pressed: RowMark?
    /// The time at the last drawing, for dates such as "Yesterday".
    private(set) var now = 0
    static let top: CGFloat = 6
    /// Where the lines stand; made new with every `relayout`.
    private(set) var flow = Flow(count: 0, line: 20)

    init(_ look: Look, _ part: Part, _ model: FolderModel) {
        self.look = look
        self.part = part
        self.model = model
        layout = RowLayout(width: 100, height: 20, iconSize: 10, look.settings, columns: false, places: false)
        super.init(frame: .zero)
        scroll.documentView = self
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.verticalScrollElasticity = .allowed
        scroll.horizontalScrollElasticity = .none
        NotificationCenter.default.addObserver(self, selector: #selector(scrollerChanged), name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        registerForDraggedTypes(BrowserController.taken)
        connect(dots)
        connect(asked)
    }
    required init?(coder: NSCoder) { nil }
    /// Out of the window for good. The two hold each other, so without this neither would ever leave the memory.
    func leave() {
        scroll.removeFromSuperview()
        scroll.documentView = nil
    }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    /// macOS goes back to wide scroll bars when a mouse is connected; they would cover the last column.
    @objc private func scrollerChanged() { scroll.scrollerStyle = .overlay }

    /// The colours of the tags; it has to know the folder.
    let dots = OnDemand<[Tag.Color]>([]) { path, mayLook in mayLook ? Tag.of(path).map(\.color).filter { $0 != .none }.suffix(3) : [] }
    /// What stands in the columns that need a question of their own. It has to know the folder, too.
    let asked = OnDemand<[Settings.Column: String]>([:]) { _, _ in [:] }
    private var askedFor: (columns: Set<Settings.Column>, showHidden: Bool) = ([], false)
    private func connect<Value>(_ one: OnDemand<Value>) {
        one.mayLook = { [weak self] in self?.owner?.placesToLook ?? { _ in false } }
        one.onScreen = { [weak self] in self.map { view in view.visibleRows.map(view.model.relativePath) } ?? [] }
        one.changed = { [weak self] names in self.map { view in view.visibleRows.filter { names.contains(view.model.relativePath($0)) }.forEach { view.setNeedsDisplay(view.rect($0)) } } }
    }
    private func answer(_ column: Settings.Column, _ row: Int) -> String {
        let columns = Set(look.settings.columns.filter(\.isAsked)), showHidden = model.showHidden
        if askedFor != (columns, showHidden) {
            askedFor = (columns, showHidden)
            asked.forget()
            asked.ask = { AskedColumns.of($0, columns, showHidden: showHidden, mayLook: $1) }
        }
        return asked.of(model.relativePath(row))[column] ?? ""
    }

    // MARK: Small pictures

    /// nil while this view shows icons only.
    private(set) var thumbnails: Thumbnails?
    /// The whole path of a row, for its picture.
    private var path: (Int) -> String = { _ in "" }

    func showPictures(_ path: @escaping (Int) -> String) {
        self.path = path
        guard thumbnails == nil else { return }
        let new = Thumbnails()
        new.onScreen = { [weak self] in self.map { view in view.visibleRows.compactMap { row in view.want(row, view.model.entry(row)).map { (row, $0) } } } ?? [] }
        new.arrived = { [weak self] row in self.map { if row < $0.model.count { $0.setNeedsDisplay($0.rect(row)) } } }
        thumbnails = new
        needsDisplay = true
    }
    func hidePictures() {
        guard thumbnails != nil else { return }
        thumbnails?.close()
        thumbnails = nil
        needsDisplay = true
    }
    private func want(_ row: Int, _ entry: Entry) -> Thumbnails.Want? {
        guard entry.isReadableFile, !entry.flags.contains(.link), model.listing.archive == nil, model.kind(row).hasPicture else { return nil }
        return Thumbnails.Want(path: path(row), modified: entry.modified, size: entry.size, side: iconSizeForMac)
    }
    /// The picture if it is there; if it is not, it will be asked for once the view rests.
    func thumbnail(_ row: Int, _ entry: Entry) -> CGImage? {
        guard let thumbnails, let want = want(row, entry) else { return nil }
        let image = thumbnails.image(want)
        if image == nil, !thumbnails.knows(want) { thumbnails.moved() }
        return image
    }
    @objc private func scrolled() { thumbnails?.moved() }

    // MARK: Measures

    /// The height of one line.
    var rowHeight: CGFloat { max(part == .list ? look.settings.rowHeight : look.settings.millerRowHeight, (look.settings.fontSize * 1.35).rounded()) }
    private var iconSize: CGFloat { min(look.settings.iconSize, rowHeight - 4) }
    /// How large the icons are that come from macOS.
    var iconSizeForMac: CGFloat { iconSize }
    /// Items side by side in one line, what each of them gets, and what is left free at both sides.
    var across: Int { 1 }
    var margin: CGFloat { 0 }
    var cellWidth: CGFloat { bounds.width }

    func rect(_ row: Int) -> CGRect { CGRect(x: margin + CGFloat(flow.column(of: row)) * cellWidth, y: flow.y(of: row), width: cellWidth, height: rowHeight) }
    /// The part of an item's place that belongs to it. Beside it an area can be drawn.
    func hitRect(_ row: Int) -> CGRect { rect(row).insetBy(dx: RowLayout.inset, dy: 0) }
    /// A row under the point, but not in the free strips beside it, where an area can be drawn.
    func row(at point: CGPoint, strips: Bool = false) -> Int? {
        let column = across == 1 ? 0 : Int(((point.x - margin) / cellWidth).rounded(.down))
        guard let row = flow.item(column: column, y: point.y), row < model.count else { return nil }
        let hit = hitRect(row)
        return strips || (point.x >= hit.minX && point.x <= hit.maxX && point.y >= hit.minY && point.y <= hit.maxY) ? row : nil
    }
    /// The rows in the lines between these heights.
    private func rows(from: CGFloat, to: CGFloat) -> Range<Int> {
        let all = flow.items(from: from, to: to)
        return all.lowerBound..<max(all.lowerBound, min(all.upperBound, model.count))
    }

    private var headingHeight: CGFloat { (look.settings.fontSize * 2.3).rounded() }
    private func makeFlow() -> Flow { Flow(count: model.count, across: across, line: rowHeight, top: RowsView.top, starts: model.headings.map(\.row), heading: headingHeight) }

    /// Folders open inside the list, but neither among finds nor in the grid.
    var hasArrows: Bool { part == .list && !showsPlaces }
    /// How far the row is moved to the right. The name keeps at least a little room.
    private func indent(_ row: Int) -> CGFloat { min(CGFloat(model.depth(row)) * RowLayout.step, max(0, layout.name.upperBound - layout.name.lowerBound - 60)) }
    private func arrowRect(_ row: Int) -> CGRect {
        let r = rect(row)
        return CGRect(x: layout.icon.minX - 18 + indent(row), y: r.minY, width: 18, height: r.height)
    }

    /// To be called when rows, size or settings changed.
    func relayout() {
        let clip = scroll.contentSize
        if frame.width != clip.width { setFrameSize(NSSize(width: clip.width, height: frame.height)) }
        flow = makeFlow()
        let height = max(clip.height, flow.height + RowsView.top)
        layout = RowLayout(width: clip.width, height: rowHeight, iconSize: iconSize, look.settings, columns: part == .list, places: showsPlaces, arrows: hasArrows)
        if frame.height != height { setFrameSize(NSSize(width: clip.width, height: height)) }
        needsDisplay = true
    }

    /// Scrolls just as far as needed, with one more row in view so that one sees what comes next.
    func reveal(_ row: Int) {
        let visible = scroll.contentView.bounds, r = rect(row)
        let margin = min(rowHeight, max(0, (visible.height - rowHeight) / 2))
        var y = visible.minY
        if r.minY - margin < y { y = r.minY - margin } else if r.maxY + margin > visible.maxY { y = r.maxY + margin - visible.height }
        scrollTo(y)
    }

    func scrollTo(_ y: CGFloat) {
        let to = max(0, min(y, frame.height - scroll.contentView.bounds.height))
        guard to != scroll.contentView.bounds.minY else { return }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: to))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// How many lines fit on the screen.
    var rowsOnScreen: Int { max(1, Int(scroll.contentView.bounds.height / rowHeight)) }

    /// macOS prepares several screens above and below while idle. One half is enough for smooth scrolling and saves memory.
    override func prepareContent(in rect: NSRect) {
        let v = visibleRect
        super.prepareContent(in: rect.intersection(v.insetBy(dx: 0, dy: -v.height / 2)))
    }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        guard let p = Painter(look) else { return }
        p.fill(dirty, .panel)
        for (group, heading) in model.headings.enumerated() where group < flow.starts.count {
            let y = flow.headingY(group)
            guard y < dirty.maxY, y + headingHeight > dirty.minY else { continue }
            p.text(heading.title, .small, .muted, x: RowLayout.inset + 10, middle: y + headingHeight * 0.62)
        }
        let seen = rows(from: dirty.minY, to: dirty.maxY)
        if !seen.isEmpty {
            now = Int(Date().timeIntervalSince1970)
            for row in seen { draw(row, p) }
        }
        if let area {
            p.fill(area, .accent, radius: 3, opacity: 0.15)
            p.frame(area, .accent, radius: 3)
        }
        if let dropRow {
            let box = hitRect(dropRow).insetBy(dx: 0, dy: 1)
            p.fill(box, .accent, radius: look.radius * 0.7, opacity: 0.25)
            p.frame(box, .accent, radius: look.radius * 0.7, width: 2)
        }
        else if isDropGoal { p.frame(visibleRect.insetBy(dx: 3, dy: 3), .accent, radius: look.radius * 0.7, width: 2) }
    }

    func draw(_ row: Int, _ p: Painter) {
        let r = rect(row).insetBy(dx: RowLayout.inset, dy: 0), entry = model.entry(row), middle = r.midY
        let isSelected = model.isSelected(row), isCursor = model.cursor == row
        // In columns the way one came is marked softly, and the item one is on strongly.
        let strong = part == .column && isCursor && isSelected && isActive
        var textRole = Palette.Role.text
        if isSelected {
            let group = flow.group(of: row)
            let above = row > 0 && model.isSelected(row - 1) && flow.group(of: row - 1) == group, below = row + 1 < model.count && model.isSelected(row + 1) && flow.group(of: row + 1) == group
            if strong { p.fill(r.insetBy(dx: 0, dy: 1), .accent, radius: look.radius * 0.7) } else { block(r, joinsAbove: above, joinsBelow: below, p) }
            textRole = strong ? .on_accent : .on_selection
        }
        if isCursor, !strong, isActive, part != .trail, part != .peek { p.frame(r.insetBy(dx: 0, dy: 1), .accent, radius: look.radius * 0.7, width: 1.5) }

        let faded = isFaded(row, entry)
        if faded { p.context.saveGState(); p.context.setAlpha(0.6) }
        let indent = indent(row)
        if hasArrows, owner?.canUnfold(self, row) == true {
            let isOpen = owner?.isUnfolded(self, row) == true, box = arrowRect(row)
            p.symbol(isOpen ? "chevron.down" : "chevron.right", isSelected ? .on_selection : .muted, at: CGPoint(x: box.midX, y: middle), size: 8, bold: true)
        }
        let icon = CGRect(x: layout.icon.minX + indent, y: r.minY + layout.icon.minY, width: layout.icon.width, height: layout.icon.height)
        if let image = thumbnail(row, entry) { p.image(image, image.fitted(in: icon)) } else { drawIcon(row, entry, icon, strong ? .on_accent : nil, p) }
        let nameStart = layout.name.lowerBound + indent
        var width = layout.name.upperBound - nameStart
        if part != .list, entry.opensAsFolder {
            width -= 16
            p.symbol("chevron.right", strong ? .on_accent : isSelected ? .on_selection : .muted, at: CGPoint(x: r.maxX - 14, y: middle), size: 9, bold: true)
        }
        let colors = dots.of(model.relativePath(row))
        if !colors.isEmpty { width -= CGFloat(colors.count) * RowsView.dotStep + 4 }
        for (i, color) in colors.enumerated() { p.dot(color, at: CGPoint(x: nameStart + width + 4 + (CGFloat(i) + 0.5) * RowsView.dotStep, y: middle), size: RowsView.dotSize) }
        p.text(model.name(row), .normal, textRole, x: nameStart, middle: middle, width: width, cutMiddle: look.settings.longNames == .middle)
        for other in layout.others {
            let text: String
            switch other.content {
            case .place: text = Paths.parent("/" + model.relativePath(row)).map { $0 == "/" ? "here" : String($0.dropFirst()) } ?? ""
            case .column(let column): text = value(column, row, entry)
            }
            p.text(text, .normal, isSelected ? .on_selection : .muted, x: other.x, middle: middle, width: other.width, cutMiddle: other.content == .place)
        }
        if faded { p.context.restoreGState() }
    }

    static let dotSize: CGFloat = 8, dotStep: CGFloat = 11

    func isFaded(_ row: Int, _ entry: Entry) -> Bool { entry.flags.contains(.hidden) || entry.flags.contains(.onlyInCloud) || owner?.isCut(self, row) == true }

    /// Selected rows that touch become one block.
    private func block(_ r: CGRect, joinsAbove: Bool, joinsBelow: Bool, _ p: Painter) {
        var r = r
        if !joinsAbove { r.origin.y += 1; r.size.height -= 1 }
        if !joinsBelow { r.size.height -= 1 }
        let radius = look.radius * 0.7
        p.fill(r, .selection, radius: radius)
        if joinsAbove { p.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: min(radius, r.height / 2)), .selection) }
        if joinsBelow { p.fill(CGRect(x: r.minX, y: r.maxY - min(radius, r.height / 2), width: r.width, height: min(radius, r.height / 2)), .selection) }
    }

    func drawIcon(_ row: Int, _ entry: Entry, _ rect: CGRect, _ role: Palette.Role?, _ p: Painter) {
        let index = Int(model.rows[row])
        if look.settings.icons == .system || entry.flags.contains(.package) {
            let own = entry.flags.contains(.package) ? iconFromMac?(row) : nil
            if let image = own ?? look.symbols.icon(ending: model.listing.fileExtension(index), isFolder: entry.opensAsFolder, size: rect.width) { return p.image(image, rect) }
        }
        let kind = model.kind(row)
        p.symbol(kind.symbol, role ?? kind.role, at: CGPoint(x: rect.midX, y: rect.midY), size: rect.width * 0.78)
        if entry.flags.contains(.link), kind.family != .link {
            p.symbol("arrow.up.right", role ?? .muted, at: CGPoint(x: rect.maxX + 3, y: rect.minY + 3), size: 6.5, bold: true)
        }
    }
    /// The own icon of a program; the owner knows the path.
    var iconFromMac: ((Int) -> CGImage?)?

    func value(_ column: Settings.Column, _ row: Int, _ entry: Entry) -> String {
        let w = look.settings.wording
        switch column {
        case .kind: return model.kind(row).name
        case .size: return model.size(row).map(w.size) ?? "–"
        case .changed: return w.date(entry.modified, now: now)
        case .created: return w.date(entry.created, now: now)
        case .added: return w.date(entry.added, now: now)
        case .items: return entry.opensAsFolder ? answer(column, row) : "–"
        case .tags, .permissions, .owner: return answer(column, row)
        }
    }

    // MARK: Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let row = row(at: point) else {
            areaStart = point
            pressed = nil
            owner?.rows(self, dragged: [])
            return
        }
        if hasArrows, arrowRect(row).contains(point), owner?.canUnfold(self, row) == true { pressed = nil; owner?.rows(self, unfolds: row); return }
        pressed = RowMark(row, model)
        pressedAt = point
        if event.clickCount == 2, event.modifierFlags.isDisjoint(with: [.command, .shift]) { owner?.rows(self, opened: row) } else { owner?.rows(self, pressed: row, event.modifierFlags) }
    }

    override func mouseDragged(with event: NSEvent) {
        if let mark = pressed, let start = pressedAt {
            let to = convert(event.locationInWindow, from: nil)
            guard hypot(to.x - start.x, to.y - start.y) > 4 else { return }
            pressed = nil
            if let row = mark.row(in: model) { owner?.rows(self, drag: row, event) }
            return
        }
        guard let start = areaStart else { return }
        autoscroll(with: event)
        let to = convert(event.locationInWindow, from: nil)
        area = CGRect(x: min(start.x, to.x), y: min(start.y, to.y), width: abs(to.x - start.x), height: abs(to.y - start.y))
        // Only the lines the area reaches, and in them the items it touches.
        let touched = rows(from: area!.minY, to: area!.maxY).filter { row in
            let hit = hitRect(row)
            return area!.maxX >= hit.minX && area!.minX <= hit.maxX && area!.maxY >= hit.minY && area!.minY <= hit.maxY
        }
        owner?.rows(self, dragged: IndexSet(touched))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        areaStart = nil
        if area != nil { area = nil; needsDisplay = true }
        let point = convert(event.locationInWindow, from: nil)
        if let row = pressed?.row(in: model), row == self.row(at: point), event.clickCount == 1 || event.modifierFlags.contains(.command) { owner?.rows(self, released: row, event.modifierFlags) }
        pressed = nil
    }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2, let row = row(at: convert(event.locationInWindow, from: nil)) else { return super.otherMouseUp(with: event) }
        owner?.rows(self, middleClicked: row)
    }

    override func menu(for event: NSEvent) -> NSMenu? { owner?.rows(self, menuFor: row(at: convert(event.locationInWindow, from: nil))) }

    // MARK: Dragging files

    private var pressedAt: CGPoint?
    private var dropMark: RowMark?
    private var dropRow: Int? { dropMark?.row(in: model) }
    private var isDropGoal = false

    /// The rows as they are drawn, for the drag.
    func pictures(_ rows: [Int]) -> [(NSImage, CGRect)] { rows.prefix(12).map(picture) }
    func picture(_ row: Int) -> (NSImage, CGRect) {
        let indent = indent(row), width = min(bounds.width, layout.name.lowerBound + indent + look.lines.line(model.name(row), .init(font: .normal, role: .text)).width + 16)
        let r = rect(row), frame = CGRect(x: r.minX, y: r.minY, width: width, height: r.height)
        let image = NSImage(size: frame.size, flipped: true) { [look, layout] _ in
            MainActor.assumeIsolated {
                guard let p = Painter(look) else { return }
                p.fill(CGRect(origin: .zero, size: frame.size).insetBy(dx: 8, dy: 1), .field, radius: look.radius * 0.7)
                self.drawIcon(row, self.model.entry(row), layout.icon.offsetBy(dx: indent, dy: 0), nil, p)
                p.text(self.model.name(row), .normal, .text, x: layout.name.lowerBound + indent, middle: frame.height / 2)
            }
            return true
        }
        return (image, frame)
    }
    /// Where a name is changed.
    func nameRect(_ row: Int) -> CGRect {
        let r = rect(row), height = min(r.height - 4, 2 * ceil(look.settings.fontSize * 0.85))
        let start = layout.name.lowerBound + indent(row)
        return CGRect(x: start - NameField.edge, y: r.midY - height / 2, width: layout.name.upperBound - start + 2 * NameField.edge, height: height)
    }

    /// A folder, or the open one that the row under the pointer is in.
    private func goal(_ info: NSDraggingInfo) -> Int? { row(at: convert(info.draggingLocation, from: nil)).flatMap { model.entry($0).opensAsFolder ? $0 : model.rowAbove($0) } }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { draggingUpdated(info) }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation {
        let at = convert(info.draggingLocation, from: nil), visible = scroll.contentView.bounds
        if at.y < visible.minY + 24 { scrollTo(visible.minY - 12) } else if at.y > visible.maxY - 24 { scrollTo(visible.minY + 12) }
        var row = goal(info), operation = owner?.rows(self, dragOver: row, info) ?? []
        // The row can't take it, but the folder around it may.
        if operation == [], row != nil { row = nil; operation = owner?.rows(self, dragOver: nil, info) ?? [] }
        show(operation == [] ? nil : row, operation != [] && row == nil)
        return operation
    }
    override func draggingExited(_ info: NSDraggingInfo?) {
        show(nil, false)
        owner?.rowsDragLeft()
    }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        let mark = dropMark, row = dropRow
        show(nil, false)
        // The folder that was marked is gone. Nobody has chosen the one around it.
        if mark != nil, row == nil { return false }
        return owner?.rows(self, dropAt: row, info) ?? false
    }
    private func show(_ row: Int?, _ whole: Bool) {
        guard row != dropRow || row == nil && dropMark != nil || whole != isDropGoal else { return }
        (dropMark, isDropGoal) = (row.map { RowMark($0, model) }, whole)
        needsDisplay = true
    }

    var visibleRows: Range<Int> { rows(from: visibleRect.minY, to: visibleRect.maxY) }

    // MARK: Screen readers

    private var elements: [Int: RowElement] = [:]
    var spokenName = "Files"
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .list }
    override func accessibilityLabel() -> String? { spokenName }
    /// Only the rows on the screen and the one under the cursor; a folder may have 100,000.
    override func accessibilityChildren() -> [Any]? {
        var rows = Array(visibleRows)
        if let c = model.cursor, !rows.contains(c) { rows.append(c); rows.sort() }
        elements = elements.filter { rows.contains($0.key) }
        return rows.map(element)
    }
    override func accessibilityPerformShowMenu() -> Bool { owner?.rows(self, showsMenuFor: model.cursor); return true }
    override func accessibilitySelectedChildren() -> [Any]? { (accessibilityChildren() as? [RowElement])?.filter { model.isSelected($0.row) } }
    private func element(_ row: Int) -> RowElement {
        let e = elements[row] ?? RowElement(row)
        elements[row] = e
        now = Int(Date().timeIntervalSince1970)
        let entry = model.entry(row), r = rect(row)
        let details = part == .list ? look.settings.columns.map { value($0, row, entry) } : [model.kind(row).name]
        let mark = RowMark(row, model)
        e.press = { [weak self] in self.map { view in mark.row(in: view.model).map { view.owner?.rows(view, opened: $0) } } }
        e.showMenu = { [weak self] in self.map { view in mark.row(in: view.model).map { view.owner?.rows(view, showsMenuFor: $0) } } }
        e.setAccessibilityParent(self)
        e.setAccessibilityRole(.staticText)
        let under = model.headings.isEmpty ? [] : [model.headings[flow.group(of: row)].title]
        let tags = dots.of(model.relativePath(row)).map { "tag \($0.name)" } + (owner?.isUnfolded(self, row) == true ? ["open"] : []) + (model.rowAbove(row).map { ["in \(model.name($0))"] } ?? [])
        e.setAccessibilityLabel(([model.name(row)] + details + tags + under).joined(separator: ", "))
        e.setAccessibilitySelected(model.isSelected(row))
        e.setAccessibilityFocused(model.cursor == row)
        e.setAccessibilityFrameInParentSpace(CGRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height))
        return e
    }
    func tellScreenReader() {
        guard NSWorkspace.shared.isVoiceOverEnabled, let c = model.cursor, isActive else { return }
        NSAccessibility.post(element: element(c), notification: .focusedUIElementChanged)
        NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
    }
}

@MainActor final class RowElement: NSAccessibilityElement {
    let row: Int
    var press: (() -> Void)?, showMenu: (() -> Void)?
    init(_ row: Int) { self.row = row }
    override func accessibilityPerformPress() -> Bool { press?(); return true }
    override func accessibilityPerformShowMenu() -> Bool { showMenu?(); return true }
}

extension RowsView: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        owner?.dragsMove == true ? [.copy, .move, .generic, .link, .delete] : [.copy, .link]
    }
    func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) {
        guard operation == .delete else { return }
        let urls = session.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [NSURL] ?? []
        owner?.rows(self, draggedToTrash: urls.compactMap(\.path))
    }
}
