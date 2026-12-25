import AppKit
import BrowserCore

/// Places, pinned folders and disks.
@MainActor final class SidebarView: ZonedView {
    enum Section: String { case places = "Places", pins = "Pinned", disks = "Disks" }
    struct Row: Equatable {
        let section: Section
        let place: Place
        var disk: Disk?
        /// The row that stands for several disk images; it is no place.
        var fold: (count: Int, isOpen: Bool)?
        var isFolder: Bool { fold == nil }
        var id: String { section.rawValue + place.path }
        static func == (a: Row, b: Row) -> Bool { a.section == b.section && a.place == b.place && a.disk == b.disk && a.fold?.count == b.fold?.count && a.fold?.isOpen == b.fold?.isOpen }
    }
    var rows: [Row] = [] {
        didSet {
            guard rows != oldValue else { return }
            // A disk may come or go at any moment: the marks stay with their rows, not with their numbers.
            func now(_ i: Int?) -> Int? { i.flatMap { oldValue.indices.contains($0) ? oldValue[$0].id : nil }.flatMap { id in rows.firstIndex { $0.id == id } } }
            (goal, isGoalLost) = (now(goal), isGoalLost || goal != nil && now(goal) == nil)
            if let i = cursor { cursor = now(i) ?? (rows.isEmpty ? nil : min(i, rows.count - 1)) }
            relayout()
        }
    }
    /// The folder of the tab in front.
    var folder = "" { didSet { if folder != oldValue { rebuild() } } }
    /// The row under the cursor while the keys go to the sidebar.
    var cursor: Int? { didSet { if cursor != oldValue { rebuild(); cursor.map(reveal) } } }
    var onOpen: (Place) -> Void = { _ in }
    var onOpenTab: (Place) -> Void = { _ in }
    var onFold: () -> Void = {}
    /// What would happen to something that is dropped on a place, and the drop itself.
    var onDragOver: (Place?, NSDraggingInfo) -> NSDragOperation = { _, _ in [] }
    var onDrop: (Place, NSDraggingInfo) -> Bool = { _, _ in false }
    var onDragLeft: () -> Void = {}
    /// Folders that are dragged in can stay as pins; `onPin` gets the pin they go before, nil for the end.
    var canPin: (NSDraggingInfo) -> Bool = { _ in false }
    var onPin: (NSDraggingInfo, String?) -> Bool = { _, _ in false }
    var onMovePin: (String, String?) -> Void = { _, _ in }
    /// Where a pin would go: before which one, and how high the line stands.
    typealias Slot = (before: String?, y: CGFloat)
    private(set) var slot: Slot? { didSet { if slot?.y != oldValue?.y { needsDisplay = true } } }
    /// The pin that is being dragged to another place.
    private var moved: (path: String, start: CGPoint, isUnderWay: Bool)?
    private var goal: Int? { didSet { if goal != oldValue { needsDisplay = true } } }
    /// The marked disk went away under the drag, and the pointer hasn't said since where to go instead.
    private var isGoalLost = false
    var onEject: (Place) -> Void = { _ in }
    var onMenu: (Row) -> NSMenu? = { _ in nil }
    let scroll = NSScrollView()
    private static let rowHeight: CGFloat = 32, diskHeight: CGFloat = 40, headHeight: CGFloat = 32

    override init(_ look: Look) {
        super.init(look)
        scroll.documentView = self
        registerForDraggedTypes(BrowserController.taken)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.verticalScrollElasticity = .none
        scroll.automaticallyAdjustsContentInsets = false
    }
    required init?(coder: NSCoder) { nil }
    /// Out of the window for good. The two hold each other, so without this neither would ever leave the memory.
    func leave() {
        scroll.removeFromSuperview()
        scroll.documentView = nil
    }

    private var frames: (rows: [CGRect], heads: [(Section, CGFloat)], height: CGFloat) {
        var y: CGFloat = 4, all: [CGRect] = [], heads: [(Section, CGFloat)] = []
        for (i, row) in rows.enumerated() {
            if i == 0 || rows[i - 1].section != row.section {
                if i > 0 { y += 10 }
                heads.append((row.section, y + SidebarView.headHeight / 2))
                y += SidebarView.headHeight
            }
            let h = row.disk == nil || row.disk?.total == 0 ? SidebarView.rowHeight : SidebarView.diskHeight
            all.append(CGRect(x: 10, y: y, width: bounds.width - 20, height: h))
            y += h
        }
        return (all, heads, y + 8)
    }

    func relayout() {
        let clip = scroll.contentSize
        setFrameSize(NSSize(width: clip.width, height: max(clip.height, frames.height)))
        rebuild()
    }
    private func reveal(_ row: Int) { if rows.indices.contains(row) { scrollToVisible(frames.rows[row].insetBy(dx: 0, dy: -20)) } }

    /// The place one is in: the one with the longest path that holds the folder, but only itself or a pin, so that Home isn't lit everywhere.
    private var here: Int? { rows.firstIndex { $0.place.path == folder && $0.disk == nil } ?? rows.firstIndex { $0.place.path == folder } }

    override func makeZones() -> [Zone] {
        let here = here
        let frames = frames.rows
        let all = zip(rows, frames).enumerated().map { i, pair in
            let (row, rect) = pair
            if let fold = row.fold { return Zone(rect: rect, name: "\(fold.isOpen ? "Hide" : "Show") \(row.place.title)", action: { [weak self] in self?.onFold() }, id: row.id) }
            let tip = row.disk.flatMap { $0.total == 0 ? nil : $0 }.map { "\(look.settings.wording.size($0.free)) free of \(look.settings.wording.size($0.total))" } ?? row.place.path
            return Zone(rect: rect, name: row.place.title, isOn: i == here, tip: tip, action: { [weak self] in self?.onOpen(row.place) },
                        other: { [weak self] in self?.onOpenTab(row.place) }, menu: { [weak self] in self?.onMenu(row) }, id: row.id)
        }
        return all + zip(rows, frames).filter { $0.0.disk?.canEject == true }.map { row, rect in
            Zone(rect: eject(rect), name: "Eject \(row.place.title)", action: { [weak self] in self?.onEject(row.place) }, id: "eject " + row.id)
        }
    }
    private func eject(_ row: CGRect) -> CGRect { CGRect(x: row.maxX - 30, y: row.minY + 3, width: 26, height: 24) }

    override func paint(_ p: Painter) {
        let frames = frames, here = here
        for (section, y) in frames.heads { p.text(section.rawValue, .small, .muted, x: 20, middle: y) }
        for (i, row) in rows.enumerated() {
            let rect = frames.rows[i], isHere = i == here
            let canEject = row.disk?.canEject == true && hovered.map { zones[$0].rect.intersects(rect) } == true
            let hasBar = rect.height > SidebarView.rowHeight
            let box = !hasBar ? rect : CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - 4)
            if isHere { p.fill(box, .accent, radius: look.radius * 0.7) } else if hovered == i || canEject { p.fill(box, .field, radius: look.radius * 0.7) }
            if goal == i { p.fill(box, .accent, radius: look.radius * 0.7, opacity: 0.25); p.frame(box, .accent, radius: look.radius * 0.7, width: 2) }
            if cursor == i { p.frame(box.insetBy(dx: isHere ? 2 : 0, dy: isHere ? 2 : 0), isHere ? .on_accent : .accent, radius: look.radius * 0.6, width: 1.5) }
            let role: Palette.Role = isHere ? .on_accent : .text
            let middle = !hasBar ? rect.midY : rect.minY + 15
            p.symbol(row.place.symbol, row.fold == nil ? role : .muted, at: CGPoint(x: rect.minX + 20, y: middle), size: 13)
            p.text(row.place.title, .normal, row.fold == nil ? role : .muted, x: rect.minX + 38, middle: middle, width: rect.width - (canEject ? 72 : 48), cutMiddle: true)
            if let fold = row.fold { p.symbol(fold.isOpen ? "chevron.down" : "chevron.right", .muted, at: CGPoint(x: rect.maxX - 17, y: middle), size: 9, bold: true) }
            if canEject { p.symbol("eject.fill", isHere ? .on_accent : .muted, at: CGPoint(x: eject(rect).midX, y: middle), size: 10) }
            if let disk = row.disk, disk.total > 0 {
                let bar = CGRect(x: rect.minX + 38, y: rect.minY + 27, width: rect.width - 50, height: 3)
                p.fill(bar, isHere ? .on_accent : .line, radius: 1.5, opacity: isHere ? 0.35 : 1)
                p.fill(CGRect(x: bar.minX, y: bar.minY, width: max(3, bar.width * disk.used), height: 3), isHere ? .on_accent : disk.used >= 0.9 ? .warning : .accent, radius: 1.5)
            }
        }
        if let slot {
            p.fill(CGRect(x: 11.5, y: slot.y - 3.5, width: 7, height: 7), .accent, radius: 3.5)
            p.fill(CGRect(x: 18, y: slot.y - 1, width: bounds.width - 30, height: 2), .accent, radius: 1)
        }
    }

    // MARK: Pins

    /// Between two pins, on the title above them, or below all rows. Without pins: where they will be.
    /// The middle of a row is left to the row.
    private func slot(at point: CGPoint) -> Slot? {
        let all = frames.rows, pins = rows.indices.filter { rows[$0].section == .pins }
        guard point.x >= 0, point.x < bounds.width, let end = all.last?.maxY else { return nil }
        guard let first = pins.first, let last = pins.last else {
            guard let above = rows.lastIndex(where: { $0.section == .places }), point.y > all[above].maxY else { return nil }
            let below = above + 1 < all.count ? all[above + 1].minY : .infinity
            return point.y < below || point.y > end ? (nil, all[above].maxY + 5) : nil
        }
        func next(_ i: Int) -> String? { i < last ? rows[i + 1].place.path : nil }
        for i in pins where point.y >= all[i].minY && point.y < all[i].maxY {
            if point.y < all[i].minY + all[i].height / 4 { return (rows[i].place.path, all[i].minY) }
            return point.y >= all[i].maxY - all[i].height / 4 ? (next(i), all[i].maxY) : nil
        }
        let top = first > 0 ? all[first - 1].maxY : 0
        if point.y >= top, point.y < all[first].minY { return (rows[first].place.path, all[first].minY) }
        return point.y > end ? (nil, all[last].maxY) : nil
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        let at = convert(event.locationInWindow, from: nil)
        moved = zip(rows, frames.rows).first { $0.0.section == .pins && $0.1.contains(at) }.map { ($0.0.place.path, at, false) }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let pin = moved else { return }
        let at = convert(event.locationInWindow, from: nil)
        guard pin.isUnderWay || hypot(at.x - pin.start.x, at.y - pin.start.y) > 4 else { return }
        moved?.isUnderWay = true
        // Over a pin the line goes to its nearer end, so that no part of the list is dead.
        let pins = zip(rows, frames.rows).filter { $0.0.section == .pins }
        slot = pins.first(where: { at.y >= $0.1.minY && at.y < $0.1.maxY && at.x >= 0 && at.x < bounds.width }).flatMap { row, rect in
            slot(at: CGPoint(x: at.x, y: at.y < rect.midY ? rect.minY : rect.maxY - 0.5))
        } ?? slot(at: at)
    }
    override func mouseUp(with event: NSEvent) {
        let pin = moved, to = slot
        (moved, slot) = (nil, nil)
        guard let pin, pin.isUnderWay else { return super.mouseUp(with: event) }
        // Let go anywhere else, nothing happens.
        if let to { onMovePin(pin.path, to.before) }
    }

    // MARK: Files over the sidebar

    private func place(_ info: NSDraggingInfo) -> Int? {
        let at = convert(info.draggingLocation, from: nil)
        return frames.rows.firstIndex { $0.contains(at) }.flatMap { rows[$0].isFolder ? $0 : nil }
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { draggingUpdated(info) }
    /// The line for a new pin, if folders are dragged to where pins are.
    private func newPin(_ info: NSDraggingInfo) -> Slot? { slot(at: convert(info.draggingLocation, from: nil)).flatMap { canPin(info) ? $0 : nil } }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation {
        slot = newPin(info)
        if slot != nil {
            (goal, isGoalLost) = (nil, false)
            onDragLeft()
            let offered = info.draggingSourceOperationMask
            return offered.contains(.generic) ? .generic : offered.contains(.link) ? .link : .copy
        }
        let i = place(info), operation = onDragOver(i.map { rows[$0].place }, info)
        (goal, isGoalLost) = (operation == [] ? nil : i, false)
        return operation
    }
    override func draggingExited(_ info: NSDraggingInfo?) {
        (goal, slot, isGoalLost) = (nil, nil, false)
        onDragLeft()
    }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        defer { (goal, slot, isGoalLost) = (nil, nil, false) }
        guard !isGoalLost else { return false }
        if let new = newPin(info) { return onPin(info, new.before) }
        return (goal ?? place(info)).map { onDrop(rows[$0].place, info) } ?? false
    }
    override func pressedNothing(_ event: NSEvent) { TopBar.moveWindow(window, event) }
}
