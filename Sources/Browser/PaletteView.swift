import AppKit
import BrowserCore

extension NSTextField {
    /// A field without a frame of its own, in our colours.
    @MainActor static func plain(_ look: Look, _ text: String, hint: String, isSecret: Bool = false) -> NSTextField {
        // Not NSTextField(string:), which measures a frame that is taken away at once; that takes 11 ms the first time.
        let field = isSecret ? NSSecureTextField() : NSTextField()
        field.stringValue = text
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.sendsActionOnEndEditing = true
        field.wear(look, hint: hint)
        field.setAccessibilityLabel(hint)
        field.isForNames()
        return field
    }
    /// Names and words to find, no letters: without this macOS loads its Writing Tools with the first field, for 40 ms and more.
    @MainActor func isForNames() {
        contentType = NSTextContentType(rawValue: "file name")
        if #available(macOS 15.2, *) { allowsWritingTools = false }
    }
    @MainActor func wear(_ look: Look, hint: String) {
        font = look.lines.font(.normal)
        textColor = look.palette[.text].nsColor
        placeholderAttributedString = NSAttributedString(string: hint, attributes: [.font: font!, .foregroundColor: look.palette[.muted].nsColor])
    }
    /// In the middle of a box.
    @MainActor func place(in box: CGRect) {
        // What the field itself takes for a line. The box around all signs of a font is much higher for some, and the text stood too high then.
        let height = ceil(cell?.cellSize.height ?? 18)
        frame = CGRect(x: box.minX, y: (box.midY - height / 2).rounded(), width: box.width, height: height)
    }
    @MainActor func takeKeys(_ look: Look) {
        window?.makeFirstResponder(self)
        (currentEditor() as? NSTextView)?.insertionPointColor = look.palette[.accent].nsColor
    }
}

/// One line of a list that is found by typing.
struct Choice {
    enum Sign: Equatable { case symbol(String), program(String), dot(Tag.Color) }
    /// Tells it from all others.
    let id: String
    var title: String
    /// Small, at the right end.
    var detail = ""
    /// Other words that find it.
    var words: [String] = []
    /// Its place while it isn't the beginning of its name that was typed.
    var rank = 0
    /// Only there when something is typed, and then at the end.
    var isRare = false
    var sign: Sign?
    var isOn = false
    /// Why it can't be used now.
    var note: String?
    /// What Cmd+Return does, for a line that can be opened in a new tab.
    var inTab: (@MainActor () -> Void)?
    let run: @MainActor () -> Void
}

/// A list over the window with a field above it: commands, programs, tags, servers.
@MainActor final class ChoiceView: ZonedView, NSTextFieldDelegate {
    /// After a change the marked line stays marked.
    var all: [Choice] { didSet { find(keepsPlace: true) } }
    /// What can be done with the text itself.
    var offers: (String) -> [Choice] = { _ in [] }
    private let nothing: String
    private let field: NSTextField
    private(set) var found: [Choice] = []
    private(set) var chosen = 0
    /// The first line in view.
    private var top = 0
    private var wheel: CGFloat = 0
    var onClose: () -> Void = {}
    /// The command that shows this list; pressed again, it closes it.
    var opener: Command?

    /// `nothing` is said when no line fits.
    init(_ look: Look, hint: String, nothing: String, _ all: [Choice]) {
        (self.all, self.nothing) = (all, nothing)
        field = .plain(look, "", hint: hint)
        super.init(look)
        field.delegate = self
        addSubview(field)
        find()
    }
    required init?(coder: NSCoder) { nil }
    override var look: Look { didSet { field.wear(look, hint: field.accessibilityLabel() ?? "") } }
    func takeKeys() { field.takeKeys(look) }

    /// What begins with the text comes first.
    private func find(keepsPlace: Bool = false) {
        let text = field.stringValue, words = NameTest(words: text), start = NameTest(start: text), before = found.indices.contains(chosen) ? found[chosen].id : nil
        /// First what begins with the text, then what has it in its title, then what has it in another word.
        func place(_ c: Choice) -> Int { c.isRare ? Int.max : !words.acceptsAll && ([c.title] + c.words).contains(where: start.accepts) ? Int.min : c.rank + (words.accepts(c.title) ? 0 : 1000) }
        found = all.filter { words.acceptsAll ? !$0.isRare : words.accepts(([$0.title] + $0.words).joined(separator: " ")) }
            .enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element) + (words.acceptsAll ? [] : offers(text.trimmingCharacters(in: .whitespaces)))
        (chosen, top) = keepsPlace ? (found.firstIndex { $0.id == before } ?? 0, top) : (0, 0)
        rebuild()
    }
    private func move(_ step: Int, round: Bool = false) {
        guard !found.isEmpty else { return }
        chosen = round ? (chosen + step + found.count) % found.count : max(0, min(found.count - 1, chosen + step))
        top = max(chosen - count + 1, min(top, chosen))
        rebuild()
    }
    /// True if the marked line can be opened in a new tab.
    func openInTab() -> Bool {
        guard found.indices.contains(chosen), let open = found[chosen].inTab else { return false }
        open()
        return true
    }
    /// For a list that stays open.
    func clear() { field.stringValue = ""; find() }

    func controlTextDidChange(_ notification: Notification) { find() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)): if found.indices.contains(chosen) { found[chosen].run() }
        case #selector(cancelOperation(_:)): onClose()
        case #selector(moveDown(_:)), #selector(insertTab(_:)): move(1, round: true)
        case #selector(moveUp(_:)), #selector(insertBacktab(_:)): move(-1, round: true)
        case #selector(pageDown(_:)), #selector(scrollPageDown(_:)): move(count)
        case #selector(pageUp(_:)), #selector(scrollPageUp(_:)): move(-count)
        default: return false
        }
        return true
    }

    // MARK: Drawing

    private var line: CGFloat { look.settings.fontSize + 17 }
    private var first: CGFloat { TopBar.height + 12 }
    /// As many lines as there is room for.
    private var count: Int { max(1, min(12, Int((bounds.height - first - 24 - 60) / line))) }
    private var box: CGRect {
        let width = min(bounds.width - 32, 560)
        return CGRect(x: ((bounds.width - width) / 2).rounded(), y: first, width: width, height: 52 + CGFloat(max(1, min(count, found.count))) * line + 8)
    }
    private func row(_ i: Int) -> CGRect { CGRect(x: box.minX + 8, y: box.minY + 52 + CGFloat(i - top) * line, width: box.width - 16, height: line) }
    private var inView: Range<Int> { top..<max(top, min(found.count, top + count)) }

    override func makeZones() -> [Zone] {
        top = max(0, min(top, found.count - count))
        field.place(in: CGRect(x: box.minX + 44, y: box.minY, width: box.width - 64, height: 46))
        return inView.map { i in Zone(rect: row(i), name: [found[i].title, found[i].detail].filter { !$0.isEmpty }.joined(separator: ", "), isOn: i == chosen, tip: found[i].title, action: found[i].run) }
    }
    override func pressedNothing(_ event: NSEvent) { if !box.contains(convert(event.locationInWindow, from: nil)) { onClose() } }
    override func scrollWheel(with event: NSEvent) {
        wheel -= event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / line : event.scrollingDeltaY
        let step = Int(wheel)
        guard step != 0 else { return }
        wheel -= CGFloat(step)
        top += step
        rebuild()
    }

    override func paint(_ p: Painter) {
        p.fill(bounds, .window, opacity: 0.6)
        p.fill(box, .panel, radius: look.radius * 1.2)
        p.frame(box, .line, radius: look.radius * 1.2)
        p.symbol("magnifyingglass", .muted, at: CGPoint(x: box.minX + 26, y: box.minY + 23), size: 13)
        p.fill(CGRect(x: box.minX + 1, y: box.minY + 46, width: box.width - 2, height: 1), .line)
        if found.isEmpty { p.text(nothing, .normal, .muted, x: box.minX + 24, middle: row(0).midY, width: box.width - 48) }
        for i in inView { paint(found[i], row(i), isChosen: i == chosen, isLit: hovered == i - top, p) }
    }
    private func paint(_ c: Choice, _ r: CGRect, isChosen: Bool, isLit: Bool, _ p: Painter) {
        if isChosen { p.fill(r, .selection, radius: look.radius * 0.7) } else if isLit { p.fill(r, .field, radius: look.radius * 0.7) }
        let role: Palette.Role = c.note != nil ? .muted : isChosen ? .on_selection : .text
        var left = r.minX + 14, right = r.maxX - 14
        if let sign = c.sign { draw(sign, CGPoint(x: left + 8, y: r.midY), role, p); left += 28 }
        if c.isOn { p.symbol("checkmark", isChosen ? .on_selection : .accent, at: CGPoint(x: right - 5, y: r.midY), size: 11, bold: true); right -= 24 }
        if !c.detail.isEmpty { right -= p.text(c.detail, .small, isChosen ? .on_selection : .muted, x: right, middle: r.midY, width: r.width / 2, fromRight: true) + 14 }
        left += p.text(c.title, .normal, role, x: left, middle: r.midY, width: right - left, cutMiddle: true) + 12
        if let note = c.note, isChosen { p.text(note, .small, .on_selection, x: left, middle: r.midY, width: right - left) }
    }
    private func draw(_ sign: Choice.Sign, _ at: CGPoint, _ role: Palette.Role, _ p: Painter) {
        switch sign {
        case .symbol(let name): p.symbol(name, role, at: at, size: 13)
        case .dot(let color): p.dot(color, at: at, size: 12)
        case .program(let path):
            if let icon = look.symbols.icon(path: path, size: 18, ready: { [weak self] in self?.needsDisplay = true }) { p.image(icon, CGRect(x: at.x - 9, y: at.y - 9, width: 18, height: 18)) }
        }
    }
    override func accessibilityLabel() -> String? { field.accessibilityLabel() }
}

extension BrowserController {
    /// Every command with its keys.
    func allCommands() -> ChoiceView {
        // First what one does with files; at the end what is only a key.
        let order: [Command.Group] = [.changing, .tabs, .files, .finding, .going, .sorting, .looking, .selecting, .moving]
        let own = app.ownCommands.enumerated().map { i, c in
            Choice(id: "own.\(i)", title: c.name, detail: c.key?.spelled ?? "", words: ["own command"], rank: order.count) { [weak self] in self?.closeOverlays(); self?.run(c) }
        }
        let list = ChoiceView(look, hint: "Search commands", nothing: "No matching commands", own + Command.all.filter { $0 != .command_palette }.map { c in
            Choice(id: c.rawValue, title: c.titleAlone, detail: app.keyMap.keys(for: c).first?.spelled ?? "", words: [c.rawValue] + c.otherWords, rank: (order.firstIndex(of: c.info.group) ?? order.count) + (look.settings.isOff(c) ? 100 : 0),
                   isRare: c.isOnlyAKey, note: look.settings.isOff(c) ? Settings.whyOff : nil) { [weak self] in self?.closeOverlays(); self?.run(c) }
        })
        list.opener = .command_palette
        return list
    }
}
