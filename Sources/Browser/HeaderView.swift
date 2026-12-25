import AppKit
import BrowserCore

/// The headings above the list. A click sorts, a drag moves one to another place, a drag between two makes them wider, and the menu shows other columns.
@MainActor final class HeaderView: ZonedView {
    static let height: CGFloat = 30
    var layout: () -> RowLayout?
    var sort = Sort() { didSet { if sort != oldValue { rebuild() } } }
    var onSort: (Sort.Key) -> Void = { _ in }
    var onResize: (Settings.Column, Double) -> Void = { _, _ in }
    var onMove: (_ column: Settings.Column, _ to: Settings.Column) -> Void = { _, _ in }
    var onSwitch: (Settings.Column) -> Void = { _ in }
    private var dragged: (column: Settings.Column, start: CGFloat, width: Double)?
    private var moving: (column: Settings.Column, start: CGFloat, isUnderWay: Bool)?

    init(_ look: Look, layout: @escaping () -> RowLayout?) {
        self.layout = layout
        super.init(look)
    }
    required init?(coder: NSCoder) { nil }

    private struct Heading { let title: String, key: Sort.Key?, column: Settings.Column?, x: CGFloat, width: CGFloat }
    private var headings: [Heading] {
        guard let layout = layout() else { return [] }
        let name = Heading(title: "Name", key: .name, column: nil, x: layout.name.lowerBound, width: layout.name.upperBound - layout.name.lowerBound)
        return [name] + layout.others.map { other in
            switch other.content {
            case .place: return Heading(title: "Folder", key: nil, column: nil, x: other.x, width: other.width)
            case .column(let c): return Heading(title: c.title, key: Sort.Key(rawValue: c.rawValue), column: c, x: other.x, width: other.width)
            }
        }
    }

    override func makeZones() -> [Zone] {
        headings.compactMap { h in
            guard let key = h.key else { return nil }
            return Zone(rect: CGRect(x: h.x - 6, y: 2, width: h.width + 6, height: bounds.height - 4), name: "Sort by \(h.title)", isOn: sort.key == key,
                        action: { [weak self] in self?.onSort(key) }, menu: { [weak self] in self?.columnMenu() })
        }
    }

    override func paint(_ p: Painter) {
        let middle = bounds.midY - 1
        for (i, h) in headings.enumerated() {
            let isOn = h.key != nil && h.key == sort.key, isMoving = moving?.isUnderWay == true && moving?.column == h.column
            if isMoving { p.fill(CGRect(x: h.x - 6, y: 3, width: h.width + 6, height: bounds.height - 8), .field, radius: look.radius * 0.6) }
            let lit = isMoving || isOn || hovered.map { zones[$0].rect.minX == h.x - 6 } == true
            let width = p.text(h.title, .small, lit ? .text : .muted, x: h.x, middle: middle, width: h.width - (isOn ? 14 : 0))
            if isOn { p.symbol(sort.reversed ? "chevron.down" : "chevron.up", .accent, at: CGPoint(x: h.x + width + 9, y: middle), size: 7.5, bold: true) }
            if hovered != nil, i > 0 { p.fill(CGRect(x: h.x - RowLayout.gap / 2 - 0.5, y: 8, width: 1, height: bounds.height - 17), .line) }
        }
        p.fill(CGRect(x: RowLayout.inset + 2, y: bounds.maxY - 1, width: bounds.width - 2 * RowLayout.inset - 4, height: 1), .line)
    }

    // MARK: Widths. The line left of a heading belongs to it, because the columns stand at the right.

    private func edge(_ event: NSEvent) -> Heading? {
        let x = convert(event.locationInWindow, from: nil).x
        return headings.first { $0.column != nil && abs($0.x - RowLayout.gap / 2 - x) <= 4 }
    }
    override func resetCursorRects() {
        for h in headings where h.column != nil { addCursorRect(CGRect(x: h.x - RowLayout.gap / 2 - 4, y: 0, width: 8, height: bounds.height), cursor: .resizeLeftRight) }
    }
    override func rebuild() {
        super.rebuild()
        window?.invalidateCursorRects(for: self)
    }
    override func mouseDown(with event: NSEvent) {
        if let h = edge(event), let column = h.column { dragged = (column, event.locationInWindow.x, Double(h.width)); return }
        let x = convert(event.locationInWindow, from: nil).x
        moving = headings.first { x >= $0.x - 6 && x <= $0.x + $0.width }?.column.map { ($0, x, false) }
        super.mouseDown(with: event)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let dragged else { return move(convert(event.locationInWindow, from: nil).x) }
        onResize(dragged.column, min(600, max(40, dragged.width - Double(event.locationInWindow.x - dragged.start))))
    }
    override func mouseUp(with event: NSEvent) {
        let hasMoved = moving?.isUnderWay == true
        moving = nil
        if dragged != nil { dragged = nil } else if hasMoved { needsDisplay = true } else { super.mouseUp(with: event) }
    }

    // MARK: Order

    private func move(_ x: CGFloat) {
        guard let now = moving, now.isUnderWay || abs(x - now.start) > 6 else { return }
        if !now.isUnderWay { moving!.isUnderWay = true; needsDisplay = true }
        let all = headings
        guard let own = all.firstIndex(where: { $0.column == now.column }), let to = all.firstIndex(where: { x >= $0.x && x <= $0.x + $0.width }), to != own, let other = all[to].column else { return }
        // Only when the pointer would also be on the heading after the change; otherwise two of different width would swap back and forth.
        guard to > own ? x > all[to].x + all[to].width - all[own].width : x < all[to].x + all[own].width else { return }
        onMove(now.column, other)
    }

    override func menu(for event: NSEvent) -> NSMenu? { columnMenu() }
    func columnMenu() -> NSMenu {
        let shown = look.settings.columns
        return .make("Columns", Settings.Column.allCases.map { column in MenuLine(column.title, isOn: shown.contains(column)) { [weak self] in self?.onSwitch(column) } })
    }
}
