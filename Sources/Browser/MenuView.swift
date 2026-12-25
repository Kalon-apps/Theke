import AppKit
import BrowserCore

/// One menu as the program draws it. The NSMenu only describes what stands in it. What the pointer and the keys do, and which menus are open, is up to PopUpMenu.
@MainActor final class MenuView: NSView {
    let content: NSMenu
    let items: [NSMenuItem]
    private let look: Look
    /// For people who asked macOS for stronger contrast: nothing is pale but what can't be used.
    private let isStrong: Bool
    /// The entry that is marked. While its submenu is in use it is marked less.
    var lit: Int? { didSet { if lit != oldValue { needsDisplay = true } } }
    var isBehind = false { didSet { if isBehind != oldValue { needsDisplay = true } } }
    /// How far it is scrolled, if it is longer than the screen.
    private(set) var offset: CGFloat = 0
    var onPointer: (NSEvent) -> Void = { _ in }
    /// Screen readers press an entry.
    var onPress: (Int) -> Bool = { _ in false }

    init(_ content: NSMenu, _ look: Look, isStrong: Bool) {
        (self.content, self.look, self.isStrong) = (content, look, isStrong)
        items = content.items.filter { !$0.isHidden }
        super.init(frame: .zero)
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    func canBeChosen(_ i: Int) -> Bool { items[i].isEnabled && !items[i].isSeparatorItem && !items[i].isSectionHeader }

    // MARK: Measures

    /// Between the frame and the entries; at most as much as around the files.
    var padding: CGFloat { max(4, min(6, look.settings.spacing)) }
    private var step: CGFloat { (look.settings.fontSize + 12).rounded() }
    private var side: CGFloat { padding + 10 }
    private static let mark: CGFloat = 22
    /// Room for the longest command with its shortcut, but not for a name that never ends.
    private var longest: CGFloat { look.settings.fontSize * 36 }
    private func height(_ item: NSMenuItem) -> CGFloat { item.isSeparatorItem ? 9 : step }
    private lazy var rects: [CGRect] = {
        var y = padding
        return items.map { item in
            defer { y += height(item) }
            return CGRect(x: padding, y: y, width: 0, height: height(item))
        }
    }()
    /// The height without scrolling.
    private var whole: CGFloat { (rects.last?.maxY ?? padding) + padding }
    /// Room at the left for marks, and beside it for pictures, if there are any.
    private lazy var marks: CGFloat = items.contains { $0.state == .on } ? MenuView.mark : 0
    private lazy var lead: CGFloat = marks + (items.contains { $0.image != nil } ? MenuView.mark : 0)
    private func wide(_ text: String, _ font: TextFont) -> CGFloat { look.lines.line(text, .init(font: font, role: .text)).width.rounded(.up) }
    /// What stands at the right end.
    private func detail(_ item: NSMenuItem) -> String { item.shortcut ?? "" }
    /// As large as it wants to be.
    var fittingPlace: CGSize {
        let widths = items.map { item in
            let end = item.submenu != nil ? 30 : detail(item).isEmpty ? 0 : 28 + wide(detail(item), .small)
            return item.isSectionHeader ? wide(item.title, .small) : lead + wide(item.title, .normal) + end
        }
        return CGSize(width: max(120, min(longest, 2 * side + (widths.max() ?? 0))), height: whole)
    }

    /// The place of an entry in the view.
    func rect(_ i: Int) -> CGRect { CGRect(x: padding, y: rects[i].minY - offset, width: bounds.width - 2 * padding, height: rects[i].height) }
    /// The menu, and one of its entries from edge to edge, on the screen.
    var place: CGRect { window?.frame ?? .zero }
    func placeOnScreen(_ i: Int) -> CGRect { CGRect(x: place.minX, y: place.maxY - rect(i).maxY, width: place.width, height: rect(i).height) }
    /// Entries under the signs that there are more can't be seen, so they aren't there.
    func row(at p: CGPoint) -> Int? { way(at: p) == nil ? items.indices.first { placeOnScreen($0).contains(p) } : nil }

    // MARK: Scrolling

    private var farthest: CGFloat { max(0, whole - bounds.height) }
    /// Above and below the entries there is a sign where more of them are.
    private var hasMore: (above: Bool, below: Bool) { (offset > 0, offset < farthest) }
    /// -1 on the upper sign, 1 on the lower one.
    func way(at p: CGPoint) -> CGFloat? { hasMore.above && p.y > place.maxY - step ? -1 : hasMore.below && p.y < place.minY + step ? 1 : nil }
    func scroll(by y: CGFloat) {
        let new = max(0, min(farthest, offset + y))
        if new != offset { offset = new; needsDisplay = true }
    }
    func scrollOneEntry(_ way: CGFloat) { scroll(by: way * step) }
    func reveal(_ i: Int) {
        let r = rect(i)
        if r.minY < step { scroll(by: r.minY - step) } else if r.maxY > bounds.height - step { scroll(by: r.maxY - bounds.height + step) }
    }
    /// How many entries one page has.
    var page: Int { max(1, Int(bounds.height / step) - 3) }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) { Painter(look).map(paint) }

    private func paint(_ p: Painter) {
        let radius = look.radius * 1.2
        p.fill(bounds, .panel, radius: radius)
        for i in items.indices where rect(i).maxY > 0 && rect(i).minY < bounds.height { paint(items[i], rect(i), isLit: i == lit, p) }
        let (above, below) = hasMore
        if above { sign("chevron.up", CGRect(x: 1, y: 1, width: bounds.width - 2, height: step), p) }
        if below { sign("chevron.down", CGRect(x: 1, y: bounds.height - step - 1, width: bounds.width - 2, height: step), p) }
        p.frame(bounds, isStrong ? .text : .line, radius: radius)
    }
    private func sign(_ name: String, _ r: CGRect, _ p: Painter) {
        p.fill(r, .panel, radius: look.radius)
        p.symbol(name, .muted, at: CGPoint(x: r.midX, y: r.midY), size: 9, bold: true)
    }

    private func paint(_ item: NSMenuItem, _ r: CGRect, isLit: Bool, _ p: Painter) {
        if item.isSeparatorItem { return p.fill(CGRect(x: side, y: r.midY.rounded() - 0.5, width: bounds.width - 2 * side, height: 1), isStrong ? .muted : .line) }
        let pale: Palette.Role = isStrong ? .text : .muted
        if item.isSectionHeader { p.text(item.title, .small, pale, x: side, middle: r.midY, width: bounds.width - 2 * side); return }
        if !item.isEnabled { p.context.saveGState(); p.context.setAlpha(isStrong ? 0.7 : 0.55) }
        let isStrongest = isLit && !isBehind
        if isLit { p.fill(r, isStrongest ? .selection : .field, radius: look.radius * 0.7) }
        let role: Palette.Role = isStrongest ? .on_selection : .text, small: Palette.Role = isStrongest ? .on_selection : pale
        if item.state == .on { p.symbol("checkmark", isStrongest ? .on_selection : .accent, at: CGPoint(x: side + 5, y: r.midY), size: 10, bold: true) }
        if let image = item.image, image.size.width > 0, image.size.height > 0 {
            let part = 16 / max(image.size.width, image.size.height), size = CGSize(width: image.size.width * part, height: image.size.height * part)
            let middle = side + marks + 7
            // A picture of one color is black by itself.
            if let drawn = Symbols.draw(image, size, tint: image.isTemplate ? look.palette[role].nsColor : nil) {
                p.image(drawn, CGRect(x: middle - size.width / 2, y: r.midY - size.height / 2, width: size.width, height: size.height))
            }
        }
        var right = bounds.width - side
        if item.submenu != nil { p.symbol("chevron.right", small, at: CGPoint(x: right - 3, y: r.midY), size: 9, bold: true); right -= 24 }
        if !detail(item).isEmpty { right -= p.text(detail(item), .small, small, x: right, middle: r.midY, fromRight: true) + 16 }
        p.text(item.title, .normal, role, x: side + lead, middle: r.midY, width: right - side - lead)
        if !item.isEnabled { p.context.restoreGState() }
    }

    // MARK: Pointer

    override func mouseMoved(with event: NSEvent) { onPointer(event) }
    override func cursorUpdate(with event: NSEvent) { NSCursor.arrow.set() }

    // MARK: Screen readers

    private lazy var entries: [MenuEntry?] = items.indices.map { items[$0].isSeparatorItem ? nil : MenuEntry(self, $0) }
    func entry(_ i: Int) -> MenuEntry? { entries[i] }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .menu }
    override func accessibilityLabel() -> String? { content.title.isEmpty ? "Menu" : content.title }
    override func accessibilityChildren() -> [Any]? { entries.compactMap { $0 } }
}

/// One entry for screen readers.
@MainActor final class MenuEntry: NSAccessibilityElement {
    private weak var view: MenuView?
    private let row: Int
    init(_ view: MenuView, _ row: Int) {
        (self.view, self.row) = (view, row)
        super.init()
        let item = view.items[row]
        setAccessibilityParent(view)
        setAccessibilityRole(item.isSectionHeader ? .staticText : .menuItem)
        let said = [item.title, item.state == .on ? "checked" : "", item.submenu != nil ? "submenu" : "", item.shortcut ?? ""]
        setAccessibilityLabel(said.filter { !$0.isEmpty }.joined(separator: ", "))
        setAccessibilityEnabled(item.isEnabled)
    }
    override func accessibilityFrame() -> NSRect { view?.placeOnScreen(row) ?? .zero }
    override func isAccessibilityFocused() -> Bool { view?.lit == row }
    override func accessibilityPerformPress() -> Bool { view?.onPress(row) ?? false }
}

/// The window of one menu. It never takes the keys away from the window it belongs to.
@MainActor final class MenuPanel: NSPanel {
    init(_ view: MenuView, _ frame: CGRect, _ look: Look) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // The right button works before the program is in front; closing is up to PopUpMenu.
        hidesOnDeactivate = false
        level = .popUpMenu
        collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle, .transient]
        appearance = look.appearance
        depthLimit = .twentyfourBitRGB
        contentView = view
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}
