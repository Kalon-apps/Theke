import AppKit
import BrowserCore

/// Back and forward, the path, the filter or search, and the kind of view.
@MainActor final class TopBar: ZonedView, NSTextFieldDelegate {
    static let height: CGFloat = 54
    /// Below the buttons of the window.
    static let tight: CGFloat = 40
    private static let views: [Settings.View: (name: String, symbol: String, command: Command)] = [
        .list: ("List", "list.bullet", .view_list), .columns: ("Columns", "rectangle.split.3x1", .view_columns), .grid: ("Grid", "square.grid.2x2", .view_grid),
    ]
    enum Field: Equatable { case path, find, pattern }
    enum Leaving { case enter, escape, down }

    struct Content: Equatable {
        var crumbs: [Paths.Crumb] = []
        var canGoBack = false, canGoForward = false
        var view = Settings.View.list
        var findKind = Pane.Finding.filter
        var findText = ""
        /// Where the first button stands: beside the sidebar, or beside the window's own buttons.
        var left: CGFloat = 200
    }
    var content = Content() { didSet { if content != oldValue { rebuild() } } }
    private(set) var editing: Field?
    /// A question has the keys for a moment; the typing isn't over.
    var isInterrupted = false
    private let field = NSTextField()

    var run: (Command) -> Void = { _ in }
    var onCrumb: (String) -> Void = { _ in }
    var onCrumbTab: (String) -> Void = { _ in }
    var onText: (Field, String) -> Void = { _, _ in }
    var onLeave: (Field, String, Leaving) -> Void = { _, _, _ in }
    /// Up, down and Tab in the list of possible paths; true if it was used.
    var onPathKey: (Selector) -> Bool = { _ in false }
    /// Files that are dragged over a folder of the path, and dropped on it.
    var onDragOver: (String?, NSDraggingInfo) -> NSDragOperation = { _, _ in [] }
    var onDrop: (String, NSDraggingInfo) -> Bool = { _, _ in false }
    var onDragLeft: () -> Void = {}
    private var goal: String? { didSet { if goal != oldValue { needsDisplay = true } } }

    override init(_ look: Look) {
        super.init(look)
        field.isBezeled = false
        field.isForNames()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
        registerForDraggedTypes(BrowserController.taken)
    }
    required init?(coder: NSCoder) { nil }

    // MARK: Places

    private var viewRects: [(Settings.View, CGRect)] {
        [Settings.View.list, .columns, .grid].enumerated().map { ($1, CGRect(x: bounds.width - 122 + CGFloat($0) * 38, y: 12, width: 34, height: 30)) }
    }
    var findRect: CGRect {
        let end = viewRects[0].1.minX - 12, room = end - pathStart
        var width: CGFloat = bounds.width < 700 ? 130 : 180
        // In a small window the filter is only its symbol, and while it is used it takes the place of the path.
        if room - width < 150 { width = editing == .find || editing == .pattern || !content.findText.isEmpty && editing != .path ? room : 34 }
        return CGRect(x: end - width, y: 12, width: width, height: 30)
    }
    private var pathStart: CGFloat { content.left + 72 }
    /// Empty if there is no room for it.
    var pathRect: CGRect { CGRect(x: pathStart, y: 12, width: max(0, findRect.minX - 10 - pathStart), height: 30) }
    private func arrow(_ i: CGFloat) -> CGRect { CGRect(x: content.left + 6 + i * 30, y: 12, width: 28, height: 30) }

    /// Crumbs from the right, as many as fit; the folder one is in always shows.
    private var crumbs: (items: [(crumb: Paths.Crumb, x: CGFloat, width: CGFloat)], isCut: Bool) {
        let box = pathRect
        guard !box.isEmpty else { return ([], false) }
        var room = box.width - 28, shown: [(Paths.Crumb, CGFloat)] = []
        for (i, crumb) in content.crumbs.enumerated().reversed() {
            let isLast = i == content.crumbs.count - 1
            let full = look.lines.line(crumb.title, .init(font: isLast ? .strong : .normal, role: .text)).width.rounded(.up)
            let width = isLast ? min(full, room - (i > 0 ? 28 : 0)) : min(full, 180)
            let needs = width + (isLast ? 0 : 20)
            guard isLast || room - needs >= (i > 0 ? 24 : 0) else { break }
            room -= needs
            shown.insert((crumb, width), at: 0)
        }
        let isCut = shown.count < content.crumbs.count
        var x = box.minX + 14 + (isCut ? 28 : 0)
        return (shown.map { crumb, width in
            defer { x += width + 20 }
            return (crumb, x, width)
        }, isCut)
    }

    private func crumbRect(_ x: CGFloat, _ width: CGFloat) -> CGRect { CGRect(x: x - 6, y: 14, width: width + 12, height: 26) }

    override func makeZones() -> [Zone] {
        func does(_ command: Command) -> () -> Void { { [weak self] in self?.run(command) } }
        var all = [
            Zone(rect: arrow(0), name: "Back", isEnabled: content.canGoBack, action: does(.back)),
            Zone(rect: arrow(1), name: "Forward", isEnabled: content.canGoForward, action: does(.forward)),
        ]
        if editing != .path, !pathRect.isEmpty {
            all.append(Zone(rect: pathRect, name: "Type a path", action: does(.edit_path)))
            for item in crumbs.items {
                let path = item.crumb.path
                all.append(Zone(rect: crumbRect(item.x, item.width), name: item.crumb.title, tip: path,
                                action: { [weak self] in self?.onCrumb(path) }, other: { [weak self] in self?.onCrumbTab(path) }))
            }
        }
        if editing != .find, editing != .pattern { all.append(Zone(rect: findRect, name: content.findKind == .filter ? "Filter this folder" : "Search below this folder", action: does(content.findKind == .filter ? .filter : .search))) }
        if editing != .pattern, findRect.width > 40 {
            all.append(Zone(rect: CGRect(x: findRect.minX, y: 12, width: 28, height: 30), name: content.findKind == .filter ? "Search below instead" : "Filter this folder instead",
                            action: does(content.findKind == .filter ? .search : .filter)))
        }
        if !content.findText.isEmpty, findRect.width > 40 { all.append(Zone(rect: CGRect(x: findRect.maxX - 26, y: 12, width: 26, height: 30), name: "Clear", action: does(.clear))) }
        for (view, rect) in viewRects { all.append(Zone(rect: rect, name: TopBar.views[view]!.name, isOn: content.view == view, action: does(TopBar.views[view]!.command))) }
        return all
    }

    override func paint(_ p: Painter) {
        let radius = look.radius * 0.7, middle: CGFloat = 27
        func isLit(_ rect: CGRect) -> Bool { hovered.map { zones[$0].rect == rect } ?? false }
        for (i, name, on) in [(CGFloat(0), "chevron.left", content.canGoBack), (1, "chevron.right", content.canGoForward)] {
            let r = arrow(i)
            if isLit(r) { p.fill(r, .field, radius: radius) }
            if !on { p.context.saveGState(); p.context.setAlpha(0.45) }
            p.symbol(name, on ? .text : .muted, at: CGPoint(x: r.midX, y: middle), size: 13, bold: on)
            if !on { p.context.restoreGState() }
        }

        if !pathRect.isEmpty { p.fill(pathRect, .field, radius: radius) }
        if editing == .path { p.frame(pathRect, .accent, radius: radius, width: 1.5) } else {
            let (items, isCut) = crumbs
            if isCut { p.text("…", .normal, .muted, x: pathRect.minX + 14, middle: middle) ; p.symbol("chevron.right", .muted, at: CGPoint(x: pathRect.minX + 33, y: middle), size: 8, bold: true) }
            for (i, item) in items.enumerated() {
                let isLast = i == items.count - 1
                let lit = hovered.map { zones[$0].tip == item.crumb.path } ?? false
                if goal == item.crumb.path {
                    let box = crumbRect(item.x, item.width)
                    p.fill(box, .accent, radius: radius * 0.8, opacity: 0.25); p.frame(box, .accent, radius: radius * 0.8, width: 2)
                }
                p.text(item.crumb.title, isLast ? .strong : .normal, isLast || lit ? .text : .muted, x: item.x, middle: middle, width: item.width + 1, cutMiddle: true)
                if !isLast { p.symbol("chevron.right", .muted, at: CGPoint(x: item.x + item.width + 10, y: middle), size: 8, bold: true) }
            }
        }

        let find = findRect, isFinding = editing == .find || editing == .pattern
        p.fill(find, .field, radius: radius)
        if isFinding { p.frame(find, .accent, radius: radius, width: 1.5) }
        let symbol = editing == .pattern ? "asterisk" : content.findKind == .filter ? "line.3.horizontal.decrease" : "magnifyingglass"
        p.symbol(symbol, isFinding || !content.findText.isEmpty ? .accent : .muted, at: CGPoint(x: find.minX + 17, y: middle), size: 12)
        if !isFinding, find.width > 40 {
            let text = content.findText.isEmpty ? (content.findKind == .filter ? "Filter" : "Search") : content.findText
            p.text(text, .normal, content.findText.isEmpty ? .muted : .text, x: find.minX + 32, middle: middle, width: find.width - 58)
        }
        if !content.findText.isEmpty, editing != .pattern, find.width > 40 { p.symbol("xmark.circle.fill", .muted, at: CGPoint(x: find.maxX - 14, y: middle), size: 11) }

        for (view, rect) in viewRects {
            let isOn = content.view == view
            if isOn { p.fill(rect, .accent, radius: radius) } else if isLit(rect) { p.fill(rect, .field, radius: radius) }
            p.symbol(TopBar.views[view]!.symbol, isOn ? .on_accent : .text, at: CGPoint(x: rect.midX, y: middle), size: 13)
        }
    }

    // MARK: Files over the path

    private func crumb(_ info: NSDraggingInfo) -> String? {
        let at = convert(info.draggingLocation, from: nil)
        return editing == .path ? nil : crumbs.items.first { crumbRect($0.x, $0.width).contains(at) }?.crumb.path
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { draggingUpdated(info) }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation {
        let path = crumb(info), operation = onDragOver(path, info)
        goal = operation == [] ? nil : path
        return operation
    }
    override func draggingExited(_ info: NSDraggingInfo?) {
        goal = nil
        onDragLeft()
    }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        defer { goal = nil }
        return crumb(info).map { onDrop($0, info) } ?? false
    }

    // MARK: Typing

    /// Puts a text field in place and the keys into it.
    func edit(_ what: Field, _ text: String, selectAll: Bool = true) {
        editing = what
        field.font = look.lines.font(.normal)
        field.textColor = look.palette[.text].nsColor
        let hint = what == .path ? "Folder" : what == .pattern ? "*.jpg" : content.findKind == .filter ? "Filter" : "Search"
        field.placeholderAttributedString = NSAttributedString(string: hint, attributes: [.font: field.font!, .foregroundColor: look.palette[.muted].nsColor])
        field.stringValue = text
        field.setAccessibilityLabel(what == .path ? "Path" : hint)
        placeField()
        if field.superview == nil { addSubview(field) }
        window?.makeFirstResponder(field)
        if let editor = field.currentEditor() as? NSTextView {
            editor.insertionPointColor = look.palette[.accent].nsColor
            editor.selectedTextAttributes = [.backgroundColor: look.palette[.selection].nsColor, .foregroundColor: look.palette[.on_selection].nsColor]
            editor.selectedRange = selectAll ? NSRange(location: 0, length: (text as NSString).length) : NSRange(location: (text as NSString).length, length: 0)
        }
        rebuild()
    }

    /// Takes the field away; the keys go back to the files.
    func stopEditing() {
        guard editing != nil else { return }
        editing = nil
        window?.makeFirstResponder(nil)
        field.removeFromSuperview()
        rebuild()
    }

    var typed: String { field.stringValue }
    /// Some of the text is marked, or a letter is still being put together from several keys.
    var isBusyWithText: Bool { (field.currentEditor() as? NSTextView).map { $0.hasMarkedText() || $0.selectedRange.length > 0 } ?? false }

    /// Offers the rest of a path: it is there, but selected, so the next letter replaces it.
    func suggest(_ whole: String) {
        guard editing == .path, let editor = field.currentEditor() as? NSTextView else { return }
        // A copy, since the text of the editor itself grows below.
        let typed = NSString(string: String(decoding: editor.string.utf8, as: UTF8.self))
        guard editor.selectedRange == NSRange(location: typed.length, length: 0), whole.lowercased().hasPrefix((typed as String).lowercased()), whole != typed as String else { return }
        let rest = String(whole.dropFirst((typed as String).count))
        isOffering = true
        editor.insertText(rest, replacementRange: editor.selectedRange)
        isOffering = false
        editor.selectedRange = NSRange(location: typed.length, length: (rest as NSString).length)
    }

    /// What is offered isn't typed, so nothing more is offered for it.
    private var isOffering = false

    func replaceTyped(_ text: String) {
        guard let editor = field.currentEditor() else { return }
        editor.string = text
        editor.selectedRange = NSRange(location: (text as NSString).length, length: 0)
    }

    private func placeField() {
        guard let editing else { return }
        let box = editing == .path ? pathRect.insetBy(dx: 12, dy: 0) : CGRect(x: findRect.minX + 30, y: 12, width: findRect.width - (content.findText.isEmpty ? 38 : 56), height: 30)
        let height = ceil(field.font!.boundingRectForFont.height)
        field.frame = CGRect(x: box.minX, y: (box.midY - height / 2).rounded(), width: box.width, height: height)
    }
    override func rebuild() {
        super.rebuild()
        placeField()
    }

    func controlTextDidChange(_ note: Notification) {
        guard let editing, !isOffering else { return }
        onText(editing, field.stringValue)
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard let editing else { return false }
        if editing == .path, onPathKey(selector) { return true }
        switch selector {
        case #selector(insertNewline(_:)): onLeave(editing, field.stringValue, .enter)
        case #selector(cancelOperation(_:)): onLeave(editing, field.stringValue, .escape)
        case #selector(moveDown(_:)), #selector(insertTab(_:)): onLeave(editing, field.stringValue, .down)
        default: return false
        }
        return true
    }
    /// A click somewhere else ends the typing, too.
    func controlTextDidEndEditing(_ note: Notification) {
        guard let editing, window?.firstResponder !== field.currentEditor() else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isInterrupted, self.editing == editing, self.field.currentEditor() == nil else { return }
            self.onLeave(editing, self.field.stringValue, editing == .path || editing == .pattern ? .escape : .down)
        }
    }

    // MARK: Moving the window

    override func pressedNothing(_ event: NSEvent) { TopBar.moveWindow(window, event) }

    /// The top row stands in for the title bar: a drag moves the window, a double click does what is set in macOS.
    static func moveWindow(_ window: NSWindow?, _ event: NSEvent) {
        guard let window else { return }
        guard event.clickCount == 2 else { window.performDrag(with: event); return }
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Minimize": window.performMiniaturize(nil)
        case "None": break
        default: window.performZoom(nil)
        }
    }
}

/// The folders a typed path could mean, below the path.
@MainActor final class SuggestionsView: ZonedView {
    var items: [String] = [] { didSet { rebuild() } }
    var chosen: Int? { didSet { needsDisplay = true } }
    var onChoose: (String) -> Void = { _ in }
    static let rowHeight: CGFloat = 28
    var height: CGFloat { CGFloat(items.count) * SuggestionsView.rowHeight + 12 }
    private func rect(_ i: Int) -> CGRect { CGRect(x: 6, y: 6 + CGFloat(i) * SuggestionsView.rowHeight, width: bounds.width - 12, height: SuggestionsView.rowHeight) }

    override func makeZones() -> [Zone] { items.enumerated().map { i, path in Zone(rect: rect(i), name: path, action: { [weak self] in self?.onChoose(path) }) } }
    override func paint(_ p: Painter) {
        p.fill(bounds, .field, radius: look.radius)
        p.frame(bounds, .line, radius: look.radius)
        for (i, path) in items.enumerated() {
            let r = rect(i), isOn = chosen == i, isFolder = path.hasSuffix("/")
            if isOn { p.fill(r, .accent, radius: look.radius * 0.6) } else if hovered == i { p.fill(r, .line, radius: look.radius * 0.6) }
            p.symbol(isFolder ? "folder.fill" : "doc.fill", isOn ? .on_accent : isFolder ? .folder : .file, at: CGPoint(x: r.minX + 16, y: r.midY), size: 11)
            p.text(Paths.name(isFolder ? String(path.dropLast()) : path), .normal, isOn ? .on_accent : .text, x: r.minX + 32, middle: r.midY, width: r.width - 42, cutMiddle: true)
        }
    }
}
