import AppKit
import BrowserCore

/// The row of tabs above the files.
@MainActor final class TabsView: ZonedView {
    static let height: CGFloat = 44
    struct Item: Equatable { let title: String, path: String }
    var items: [Item] = [] { didSet { if items != oldValue { rebuild() } } }
    var front = 0 { didSet { if front != oldValue { rebuild() } } }
    var onSelect: (Int) -> Void = { _ in }
    var onClose: (Int) -> Void = { _ in }
    var onNew: () -> Void = {}
    var onMove: (Int, Int) -> Void = { _, _ in }
    /// A tab is dragged away from the row; nil when it is back.
    var onAway: (Int?) -> Void = { _ in }
    /// It was let go there; the point is on the screen.
    var onLetGo: (Int, NSPoint) -> Void = { _, _ in }
    /// Files that are dragged over a tab, and dropped on it.
    var onDragOver: (Int?, NSDraggingInfo) -> NSDragOperation = { _, _ in [] }
    var onDrop: (Int, NSDraggingInfo) -> Bool = { _, _ in false }
    var onDragLeft: () -> Void = {}
    private var goal: Int? { didSet { if goal != oldValue { needsDisplay = true } } }
    private var dragged: (index: Int, start: CGFloat, moved: Bool, isAway: Bool)?
    private static let high: CGFloat = 28
    /// So far from the row a tab no longer changes places in it.
    private static let away: CGFloat = 40

    override init(_ look: Look) {
        super.init(look)
        registerForDraggedTypes(BrowserController.taken)
    }
    required init?(coder: NSCoder) { nil }

    /// Each tab as wide as its name, all narrower alike when there are many.
    private var tabs: [CGRect] {
        let room = bounds.width - 14 - 40
        let wanted = items.map { min(220, look.lines.line($0.title, .init(font: .strong, role: .text)).width + 44) }
        let total = wanted.reduce(0) { $0 + $1 + 4 }
        let most = total <= room ? 220 : max(44, room / CGFloat(max(1, items.count)) - 4)
        var x: CGFloat = 14
        let all = wanted.map { w in
            defer { x += min(w, most) + 4 }
            return CGRect(x: x, y: 10, width: min(w, most), height: TabsView.high)
        }
        // Too many for the row: those around the one in front are shown.
        guard x - 14 > room + 1, all.indices.contains(front) else { return all }
        let start = min(max(0, all[front].midX - 14 - room / 2), x - 18 - room)
        return all.map { rect in
            let moved = rect.offsetBy(dx: -start, dy: 0)
            return moved.minX >= 13 && moved.maxX <= 15 + room ? moved : CGRect(x: moved.minX < 13 ? 0 : 14 + room, y: 10, width: 0, height: 0)
        }
    }

    override func makeZones() -> [Zone] {
        var all: [Zone] = []
        let tabs = tabs
        for (i, rect) in tabs.enumerated() {
            all.append(Zone(rect: rect, name: items[i].title, isOn: i == front, tip: items[i].path, action: { [weak self] in self?.onSelect(i) }, other: { [weak self] in self?.onClose(i) }))
        }
        for (i, rect) in tabs.enumerated() where items.count > 1 && rect.width >= 60 {
            all.append(Zone(rect: cross(rect), name: "Close \(items[i].title)", action: { [weak self] in self?.onClose(i) }))
        }
        all.append(Zone(rect: CGRect(x: min(bounds.width - 34, (tabs.last?.maxX ?? 10) + 6), y: 10, width: 28, height: TabsView.high), name: "New tab", action: { [weak self] in self?.onNew() }))
        return all
    }
    private func cross(_ tab: CGRect) -> CGRect { CGRect(x: tab.maxX - 24, y: tab.midY - 9, width: 18, height: 18) }

    override func paint(_ p: Painter) {
        for (i, rect) in tabs.enumerated() where rect.width > 0 {
            let isFront = i == front, isLit = hovered.map { zones[$0].rect.intersects(rect) } ?? false
            if isFront { p.fill(rect, .field, radius: look.radius * 0.7) } else if isLit { p.fill(rect, .field, radius: look.radius * 0.7, opacity: 0.5) }
            if goal == i { p.fill(rect, .accent, radius: look.radius * 0.7, opacity: 0.25); p.frame(rect, .accent, radius: look.radius * 0.7, width: 2) }
            // Only its outline stays while it is somewhere else.
            if let dragged, dragged.isAway, dragged.index == i { p.fill(rect, .panel, radius: look.radius * 0.7); p.frame(rect, .line, radius: look.radius * 0.7); continue }
            let hasCross = items.count > 1 && isLit && rect.width >= 60
            let room = rect.width - 24
            let width = min(look.lines.line(items[i].title, .init(font: isFront ? .strong : .normal, role: .text)).width, room)
            let x = hasCross && width > rect.width - 44 ? rect.minX + 12 : rect.midX - width / 2
            p.text(items[i].title, isFront ? .strong : .normal, isFront ? .text : .muted, x: max(rect.minX + 12, x), middle: rect.midY, width: hasCross ? rect.width - 38 : room, cutMiddle: true)
            if hasCross {
                let c = cross(rect)
                if hovered.map({ zones[$0].rect == c }) == true { p.fill(c, .line, radius: 5) }
                p.symbol("xmark", .muted, at: CGPoint(x: c.midX, y: c.midY), size: 8, bold: true)
            }
        }
        if let plus = zones.last?.rect {
            if hovered == zones.count - 1 { p.fill(plus, .field, radius: look.radius * 0.7, opacity: 0.5) }
            p.symbol("plus", .muted, at: CGPoint(x: plus.midX, y: plus.midY), size: 12)
        }
    }

    // MARK: Files over a tab

    private func tab(_ info: NSDraggingInfo) -> Int? {
        let at = convert(info.draggingLocation, from: nil)
        return tabs.firstIndex { $0.contains(at) }
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { draggingUpdated(info) }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation {
        let i = tab(info), operation = onDragOver(i, info)
        goal = operation == [] ? nil : i
        return operation
    }
    override func draggingExited(_ info: NSDraggingInfo?) {
        goal = nil
        onDragLeft()
    }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        defer { goal = nil }
        return tab(info).map { onDrop($0, info) } ?? false
    }

    // MARK: Dragging a tab to another place

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        let at = convert(event.locationInWindow, from: nil)
        if let z = zone(at: at), z < items.count { dragged = (z, at.x, false, false) }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let d = dragged else { return }
        let at = convert(event.locationInWindow, from: nil), x = at.x, isAway = at.y < -TabsView.away || at.y > bounds.height + TabsView.away
        if isAway != d.isAway { dragged!.isAway = isAway; needsDisplay = true; onAway(isAway ? d.index : nil) }
        if isAway { dragged!.moved = true; return }
        guard d.moved || abs(x - d.start) > 6 else { return }
        dragged!.moved = true
        guard let to = tabs.firstIndex(where: { x >= $0.minX && x <= $0.maxX }), to != d.index else { return }
        // Only when the pointer would also be on the tab after the change; otherwise two tabs of different width would swap back and forth.
        let target = tabs[to], own = tabs[d.index].width
        guard to > d.index ? x > target.maxX - own : x < target.minX + own else { return }
        onMove(d.index, to)
        dragged!.index = to
    }
    override func mouseUp(with event: NSEvent) {
        let moved = dragged?.moved == true, away = dragged.flatMap { $0.isAway ? $0.index : nil }
        dragged = nil
        needsDisplay = true
        if let away { return onLetGo(away, window?.convertPoint(toScreen: event.locationInWindow) ?? .zero) }
        if !moved { super.mouseUp(with: event) }
    }
    override func pressedNothing(_ event: NSEvent) { TopBar.moveWindow(window, event) }
}
