import AppKit
import BrowserCore

extension NSTextField {
    /// A field without a frame of its own, in our colours.
    @MainActor static func plain(_ look: Look, _ text: String, hint: String) -> NSTextField {
        let field = NSTextField(string: text)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.font = look.lines.font(.normal)
        field.textColor = look.palette[.text].nsColor
        field.placeholderAttributedString = NSAttributedString(string: hint, attributes: [.font: field.font!, .foregroundColor: look.palette[.muted].nsColor])
        field.setAccessibilityLabel(hint)
        return field
    }
    /// In the middle of a box.
    @MainActor func place(in box: CGRect) {
        let height = font.map { ceil($0.boundingRectForFont.height) } ?? 18
        frame = CGRect(x: box.minX, y: (box.midY - height / 2).rounded(), width: box.width, height: height)
    }
    @MainActor func takeKeys(_ look: Look) {
        window?.makeFirstResponder(self)
        (currentEditor() as? NSTextView)?.insertionPointColor = look.palette[.accent].nsColor
    }
}

/// A list in a box over the window with a field above it: typing narrows the list, the arrows go through it,
/// Return takes what is marked, and Escape or a press beside the box closes it.
@MainActor class ChoiceView: ZonedView, NSTextFieldDelegate {
    private let field: NSTextField
    private(set) var chosen = 0
    /// The first line in view.
    private var top = 0
    private var wheel: CGFloat = 0

    init(_ look: Look, hint: String) {
        field = .plain(look, "", hint: hint)
        super.init(look)
        field.delegate = self
        addSubview(field)
        narrow("")
    }
    required init?(coder: NSCoder) { nil }
    func takeKeys() { field.takeKeys(look) }

    // MARK: What the list is of

    var number: Int { 0 }
    /// Keeps only what fits the text.
    func find(_ text: String) {}
    func name(of i: Int) -> String { "" }
    func paintLine(_ i: Int, in r: CGRect, isChosen: Bool, _ p: Painter) {}
    /// Said when nothing fits.
    var nothing: String { "" }
    /// nil: nothing was taken.
    func take(_ i: Int?) {}
    /// A command that means something of its own here; true if it did.
    func takes(_ command: Command) -> Bool { false }

    // MARK: Moving

    func narrow(_ text: String) {
        find(text)
        (chosen, top) = (0, 0)
        rebuild()
    }
    private func move(_ step: Int, round: Bool = false) {
        guard number > 0 else { return }
        chosen = round ? (chosen + step + number) % number : max(0, min(number - 1, chosen + step))
        top = max(chosen - count + 1, min(top, chosen))
        rebuild()
    }

    func controlTextDidChange(_ notification: Notification) { narrow(field.stringValue) }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)): if chosen < number { take(chosen) }
        case #selector(cancelOperation(_:)): take(nil)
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
        return CGRect(x: ((bounds.width - width) / 2).rounded(), y: first, width: width, height: 52 + CGFloat(max(1, min(count, number))) * line + 8)
    }
    private func row(_ i: Int) -> CGRect { CGRect(x: box.minX + 8, y: box.minY + 52 + CGFloat(i - top) * line, width: box.width - 16, height: line) }
    private var inView: Range<Int> { top..<max(top, min(number, top + count)) }

    override func makeZones() -> [Zone] {
        top = max(0, min(top, number - count))
        field.place(in: CGRect(x: box.minX + 44, y: box.minY, width: box.width - 64, height: 46))
        return inView.map { i in Zone(rect: row(i), name: name(of: i), isOn: i == chosen, action: { [weak self] in self?.take(i) }) }
    }
    override func pressedNothing(_ event: NSEvent) { if !box.contains(convert(event.locationInWindow, from: nil)) { take(nil) } }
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
        if number == 0 { p.text(nothing, .normal, .muted, x: box.minX + 24, middle: row(0).midY) }
        for i in inView {
            let r = row(i), isChosen = i == chosen
            if isChosen { p.fill(r, .selection, radius: look.radius * 0.7) } else if hovered == i - top { p.fill(r, .field, radius: look.radius * 0.7) }
            paintLine(i, in: r, isChosen: isChosen, p)
        }
    }
}

/// Every command with its keys, found by typing a part of its name.
@MainActor final class PaletteView: ChoiceView {
    private let map: KeyMap
    private(set) var shown: [Command] = []
    /// Nil if none was taken.
    var onDone: (Command?) -> Void = { _ in }

    init(_ look: Look, _ map: KeyMap) {
        self.map = map
        super.init(look, hint: "What do you want to do?")
        narrow("")
    }
    required init?(coder: NSCoder) { nil }

    func keys(_ command: Command) -> String { map.keys(for: command).prefix(2).map(\.symbols).joined(separator: "   ") }
    func isOff(_ command: Command) -> Bool { command.changesFiles && !look.settings.fileChanges }

    private static let order: [Command.Group] = [.changing, .tabs, .files, .finding, .going, .looking, .selecting, .sorting, .moving]
    override func find(_ text: String) {
        let words = NameTest(words: text), start = NameTest(start: text)
        let all = Command.all.filter { $0 != .command_palette && words.accepts(([$0.title, $0.rawValue] + $0.otherWords).joined(separator: " ")) && !(words.acceptsAll && $0.isOnlyAKey) }
        // First what one does with files, and all that begins with the text; at the end what is only a key.
        func place(_ c: Command) -> Int {
            if c.isOnlyAKey { return 30 }
            if !words.acceptsAll, ([c.title] + c.otherWords).contains(where: start.accepts) { return 0 }
            return (isOff(c) ? 12 : 1) + (PaletteView.order.firstIndex(of: c.info.group) ?? 9)
        }
        shown = all.enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element)
    }

    override var number: Int { shown.count }
    override var nothing: String { "No command is called that" }
    override func name(of i: Int) -> String { ([shown[i].title] + map.keys(for: shown[i]).map(\.symbols)).joined(separator: ", ") }
    override func take(_ i: Int?) { onDone(i.map { shown[$0] }) }
    override func paintLine(_ i: Int, in r: CGRect, isChosen: Bool, _ p: Painter) {
        let command = shown[i]
        let keys = p.text(keys(command), .small, isChosen ? .on_selection : .muted, x: r.maxX - 14, middle: r.midY, fromRight: true)
        p.text(command.title, .normal, isOff(command) ? .muted : isChosen ? .on_selection : .text, x: r.minX + 14, middle: r.midY, width: r.width - 42 - keys)
    }
    override func accessibilityLabel() -> String? { "All commands" }
}
