import AppKit
import BrowserCore

/// Gives every key to the settings first, so that none of them reaches the files behind.
@MainActor final class SettingsWindow: NSWindow {
    weak var controller: SettingsController?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 880, height: 660), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        title = "Settings"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        // macOS would take twice the memory for each picture of the window, for shades that nothing here has.
        depthLimit = .twentyfourBitRGB
        minSize = NSSize(width: 480, height: 400)
        tabbingMode = .disallowed
        isRestorable = false
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if !event.modifierFlags.isDisjoint(with: [.command, .control]), controller?.handle(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, controller?.handle(event) == true { return }
        if controller?.app.opensMenu(event, in: self) == true { return }
        super.sendEvent(event)
    }
    override var accessibilityFocusedUIElement: Any? { controller?.app.popUpMenu?.focus ?? super.accessibilityFocusedUIElement }
    override func noResponder(for selector: Selector) { if selector == #selector(keyDown(with:)) { controller?.app.outside.alert() } }
}

/// The names of the pages at the left, and below them what belongs to all.
@MainActor final class SettingsSide: ZonedView {
    struct Row { let title: String, symbol: String, isOn: Bool; var isEnabled = true; let action: @MainActor () -> Void }
    var pages: [Row] = []
    var below: [Row] = [] { didSet { rebuild() } }
    /// Only the symbols, below the window's own buttons.
    static let narrow: CGFloat = 78
    /// With all names whole.
    var wide: CGFloat { max(200, pages.map { look.lines.line($0.title, .init(font: .normal, role: .text)).width.rounded(.up) + 76 }.max() ?? 0) }
    private var isNarrow: Bool { bounds.width <= SettingsSide.narrow }

    private var step: CGFloat { look.settings.fontSize + 23 }
    private func rect(_ i: Int) -> CGRect { CGRect(x: isNarrow ? 16 : 12, y: TopBar.height + CGFloat(i) * step, width: bounds.width - (isNarrow ? 32 : 24), height: step - 3) }
    private var all: [(row: Row, rect: CGRect)] {
        let top = pages.enumerated().map { ($1, rect($0)) }
        return top + below.enumerated().map { i, row in
            // In a low window they follow the pages.
            (row, rect(0).offsetBy(dx: 0, dy: max(CGFloat(pages.count + i) * step + 8, bounds.height - TopBar.height - 12 - CGFloat(below.count - i) * step)))
        }
    }
    override func makeZones() -> [Zone] { all.map { Zone(rect: $0.rect, name: $0.row.title, isOn: $0.row.isOn, isEnabled: $0.row.isEnabled, tip: isNarrow ? $0.row.title : "", action: $0.row.action) } }

    override func paint(_ p: Painter) {
        p.fill(bounds, .window)
        for (i, one) in all.enumerated() {
            let r = one.rect, isOn = one.row.isOn, role: Palette.Role = isOn ? .on_accent : one.row.isEnabled ? .text : .muted
            if isOn { p.fill(r, .accent, radius: look.radius * 0.7) } else if hovered == i { p.fill(r, .field, radius: look.radius * 0.7) }
            if !one.row.isEnabled { p.context.saveGState(); p.context.setAlpha(0.5) }
            p.symbol(one.row.symbol, role, at: CGPoint(x: isNarrow ? r.midX : r.minX + 20, y: r.midY), size: 13)
            if !isNarrow { p.text(one.row.title, .normal, role, x: r.minX + 40, middle: r.midY, width: r.width - 48) }
            if !one.row.isEnabled { p.context.restoreGState() }
        }
    }
    override func pressedNothing(_ event: NSEvent) { TopBar.moveWindow(window, event) }
    override func accessibilityLabel() -> String? { "Pages" }
}

/// The name of the page, what it is about, and the search over all settings.
@MainActor final class SettingsHead: ZonedView {
    var title = "", about = ""
    let field: NSTextField
    var onClear: () -> Void = {}

    override init(_ look: Look) {
        field = .plain(look, "", hint: "Search settings")
        super.init(look)
        addSubview(field)
    }
    required init?(coder: NSCoder) { nil }

    func show(_ look: Look, _ title: String, _ about: String) {
        (self.title, self.about) = (title, about)
        field.font = look.lines.font(.normal)
        field.textColor = look.palette[.text].nsColor
        self.look = look
    }
    var height: CGFloat { 34 + look.settings.fontSize * 2 + 38 }
    private var searchBox: CGRect {
        // In a narrow window it gives way to the name of the page.
        let left = bounds.width - 69 - look.lines.line(title, .init(font: .heading, role: .text)).width.rounded(.up)
        let width = min(220, max(116, min(left, max(150, bounds.width * 0.34))))
        return CGRect(x: bounds.width - 26 - width, y: 30, width: width, height: look.settings.fontSize + 17)
    }
    private var clear: CGRect { CGRect(x: searchBox.maxX - 28, y: searchBox.minY, width: 28, height: searchBox.height) }

    override func makeZones() -> [Zone] {
        field.placeholderAttributedString = NSAttributedString(string: searchBox.width < 200 ? "Search" : "Search settings", attributes: [.font: field.font!, .foregroundColor: look.palette[.muted].nsColor])
        field.place(in: CGRect(x: searchBox.minX + 32, y: searchBox.minY, width: searchBox.width - 60, height: searchBox.height))
        var all = [Zone(rect: searchBox, name: "Search settings", tip: "", action: { [weak self] in self.map { $0.field.takeKeys($0.look) } })]
        if !field.stringValue.isEmpty { all.append(Zone(rect: clear, name: "Clear the search", action: { [weak self] in self?.onClear() })) }
        return all
    }
    override func paint(_ p: Painter) {
        let isUsed = field.currentEditor() != nil
        p.fill(searchBox, .field, radius: look.radius * 0.7)
        if isUsed { p.frame(searchBox, .accent, radius: look.radius * 0.7, width: 1.5) }
        p.symbol("magnifyingglass", isUsed ? .accent : .muted, at: CGPoint(x: searchBox.minX + 17, y: searchBox.midY), size: 12)
        if !field.stringValue.isEmpty { p.symbol("xmark.circle.fill", .muted, at: CGPoint(x: clear.midX, y: clear.midY), size: 11) }
        let room = searchBox.minX - 26 - 16, top = 34 + (look.settings.fontSize + 8) / 2
        p.text(title, .heading, .text, x: 26, middle: top, width: room)
        p.text(about, .normal, .muted, x: 26, middle: top + look.settings.fontSize + 14, width: bounds.width - 52)
    }
    override func pressedNothing(_ event: NSEvent) { TopBar.moveWindow(window, event) }
}
