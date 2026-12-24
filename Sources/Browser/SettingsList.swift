import AppKit
import BrowserCore

/// The rows of a page of the settings: cards with lines, and in each line the parts one can press. It knows nothing about
/// settings; SettingsController says what stands here and what a part does.
@MainActor final class SettingsList: ZonedView, NSTextFieldDelegate {
    struct Part {
        enum Kind: Equatable {
            case flag(Bool), segment(String, isOn: Bool), choice(String), chip(String, isOn: Bool), button(String), keys(String, isWaiting: Bool)
            /// How far along it is, from 0 to 1.
            case slider(Double)
            /// Text that can be typed, and how wide its box is.
            case field(String, hint: String, width: CGFloat)
            case add, reset, more(String, isOpen: Bool)
        }
        let kind: Kind
        /// For screen readers.
        let name: String
        var tip = ""
        /// A press, with the part's place for a menu.
        var act: @MainActor (CGRect) -> Void = { _ in }
        /// Left and right; without it they go to the next part.
        var step: (@MainActor (Int) -> Void)?
        /// A slider was moved so far; true when it is let go.
        var drag: (@MainActor (Double, Bool) -> Void)?
        /// What was typed into a field. Returns what is wrong with it.
        var typed: (@MainActor (String) -> String?)?
        /// What the Backspace key does here, if it isn't the whole line that goes back to its usual value.
        var remove: (@MainActor () -> Void)?
    }
    struct Line {
        let id: String
        let title: String
        var help = ""
        /// The help is about something that is wrong.
        var isWarning = false
        /// It does nothing at the moment.
        var isDim = false
        var parts: [Part] = []
        /// One of very many.
        var isTight = false
        /// Back to the usual value; nil if it has it.
        var reset: Part?
    }
    struct Card {
        var title = ""
        /// Where a press on the title leads, on the page with what was found.
        var open: (@MainActor () -> Void)?
        var lines: [Line]
    }

    var cards: [Card] = [] { didSet { relayout() } }
    /// Where the keys are. Only shown once a key was pressed.
    private(set) var focus: (line: String, part: Int)? { didSet { needsDisplay = true } }
    let scroll = NSScrollView()

    private struct Placed { let line: Line, box: CGRect, title: [String], help: [String], textWidth: CGFloat, parts: [(part: Part, rect: CGRect)] }
    private var placed: [Placed] = []
    private var boxes: [(card: CGRect, title: String, middle: CGFloat, open: (@MainActor () -> Void)?)] = []
    private var editing: (field: NSTextField, line: String, part: Int)?
    private var complaint: (line: String, text: String)?
    private var dirty = CGRect.infinite

    override init(_ look: Look) {
        super.init(look)
        scroll.documentView = self
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
    }
    required init?(coder: NSCoder) { nil }

    // MARK: Places

    private static let side: CGFloat = 26, inset: CGFloat = 14, resetWidth: CGFloat = 30, gap: CGFloat = 8
    private var fontSize: CGFloat { look.settings.fontSize }
    private var partHeight: CGFloat { (fontSize + 15).rounded() }
    private func wide(_ text: String, _ font: TextFont) -> CGFloat { look.lines.line(text, .init(font: font, role: .text)).width.rounded(.up) }

    private func width(_ kind: Part.Kind) -> CGFloat {
        switch kind {
        case .flag: return 38
        case .segment(let text, _): return wide(text, .normal) + 24
        case .choice(let text): return wide(text, .normal) + 42
        case .chip(let text, _): return wide(text, .normal) + 24
        case .button(let text): return wide(text, .normal) + 26
        case .keys(let text, _): return max(partHeight, wide(text, .normal) + 18)
        case .slider: return 150
        case .field(_, _, let width): return width
        case .add, .reset: return partHeight
        case .more: return 0
        }
    }

    /// Parts beside each other, in as many rows as they need.
    private func flow(_ parts: [Part], _ room: CGFloat) -> (rects: [CGRect], width: CGFloat, height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, widest: CGFloat = 0, rects: [CGRect] = []
        for (i, part) in parts.enumerated() {
            let w = min(room, width(part.kind))
            var joins = false
            if i > 0, case .segment = part.kind, case .segment = parts[i - 1].kind { joins = true }
            if x > 0 { x += joins ? 0 : SettingsList.gap }
            if x > 0, x + w > room { x = 0; y += partHeight + 6 }
            rects.append(CGRect(x: x, y: y, width: w, height: partHeight))
            x += w
            widest = max(widest, x)
        }
        return (rects, widest, parts.isEmpty ? 0 : y + partHeight)
    }

    private func place(_ line: Line, _ y: CGFloat) -> Placed {
        let left = SettingsList.side + SettingsList.inset, right = bounds.width - SettingsList.side - SettingsList.inset, step = fontSize + 6
        if line.parts.count == 1, case .more = line.parts[0].kind {
            let box = CGRect(x: SettingsList.side, y: y, width: bounds.width - 2 * SettingsList.side, height: partHeight + 10)
            return Placed(line: line, box: box, title: [], help: [], textWidth: 0, parts: [(line.parts[0], box)])
        }
        let room = max(40, right - left - SettingsList.resetWidth), text = complaint?.line == line.id ? complaint!.text : line.help
        let titleStyle = TextLines.Style(font: .normal, role: .text), helpStyle = TextLines.Style(font: .small, role: .muted)
        let flowed = flow(line.parts, room), titleWidth = line.title.isEmpty ? 0 : wide(line.title, .normal)
        // Beside the title if both fit, or else below it.
        let isBeside = line.parts.isEmpty || flowed.height == partHeight && flowed.width + 20 + min(titleWidth, room * 0.6) <= room
        let textWidth = max(40, isBeside && !line.parts.isEmpty ? room - flowed.width - 20 : room)
        let title = line.title.isEmpty ? [] : look.lines.wrapped(line.title, titleStyle, width: textWidth), help = text.isEmpty ? [] : look.lines.wrapped(text, helpStyle, width: textWidth)
        let textHeight = CGFloat(title.count) * step + CGFloat(help.count) * (step - 1)
        let height = isBeside ? max(textHeight, partHeight) + (line.isTight ? 8 : 16) : textHeight + 8 + flowed.height + 20
        let dx = isBeside ? left + room - flowed.width : left, dy = isBeside ? y + ((height - partHeight) / 2).rounded() : y + 10 + textHeight + 8
        var parts = zip(line.parts, flowed.rects).map { ($0, $1.offsetBy(dx: dx, dy: dy)) }
        if let reset = line.reset { parts.append((reset, CGRect(x: right - partHeight + 6, y: isBeside ? dy : y + 6, width: partHeight, height: partHeight))) }
        return Placed(line: line, box: CGRect(x: SettingsList.side, y: y, width: bounds.width - 2 * SettingsList.side, height: height), title: title, help: help, textWidth: textWidth, parts: parts)
    }

    /// To be called when the width or what stands here has changed.
    func relayout() {
        let width = scroll.contentSize.width
        guard width > 100 else { return }
        if frame.width != width { super.setFrameSize(NSSize(width: width, height: frame.height)) }
        (placed, boxes) = ([], [])
        var y: CGFloat = 4
        for card in cards {
            var middle: CGFloat = 0
            if !card.title.isEmpty { middle = y + 8; y += fontSize + 14 }
            let top = y
            for line in card.lines {
                placed.append(place(line, y))
                y = placed[placed.count - 1].box.maxY
            }
            boxes.append((CGRect(x: SettingsList.side, y: top, width: width - 2 * SettingsList.side, height: y - top), card.title, middle, card.open))
            y += 20
        }
        super.setFrameSize(NSSize(width: width, height: max(scroll.contentSize.height, y + 10)))
        if let editing, find(editing.line, editing.part) == nil { stopEditing() }
        placeField()
        rebuild()
    }
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        relayout()
    }
    private func find(_ line: String, _ part: Int) -> (part: Part, rect: CGRect)? {
        placed.first { $0.line.id == line }.flatMap { $0.parts.indices.contains(part) ? $0.parts[part] : nil }
    }
    /// Where a line stands, for tests and to bring it in view.
    func rect(of line: String) -> CGRect? { placed.first { $0.line.id == line }?.box }
    func parts(of line: String) -> [(part: Part, rect: CGRect)] { placed.first { $0.line.id == line }?.parts ?? [] }

    override func makeZones() -> [Zone] {
        placed.flatMap { p in p.parts.enumerated().map { i, one in
            var isOn = false
            switch one.part.kind {
            case .flag(let on), .segment(_, let on), .chip(_, let on): isOn = on
            default: break
            }
            return Zone(rect: one.rect, name: one.part.name, isOn: isOn, tip: one.part.tip, action: { [weak self] in self?.press(p.line.id, i) })
        } } + boxes.compactMap { box in box.open.map { open in Zone(rect: CGRect(x: box.card.minX, y: box.middle - 11, width: box.card.width, height: 22), name: box.title, tip: "", action: open) } }
    }

    // MARK: Pressing

    func press(_ line: String, _ part: Int) {
        guard let found = find(line, part) else { return }
        if case .field = found.part.kind { edit(line, part) } else { found.part.act(found.rect) }
    }

    private var dragged: (part: Part, rect: CGRect)?
    override func mouseDown(with event: NSEvent) {
        finishEditing()
        focus = nil
        let point = convert(event.locationInWindow, from: nil)
        for p in placed { for one in p.parts where one.part.drag != nil && one.rect.insetBy(dx: -4, dy: 0).contains(point) { dragged = one; return drag(to: point.x, isDone: false) } }
        super.mouseDown(with: event)
    }
    override func mouseDragged(with event: NSEvent) { drag(to: convert(event.locationInWindow, from: nil).x, isDone: false) }
    override func mouseUp(with event: NSEvent) {
        guard dragged != nil else { return super.mouseUp(with: event) }
        drag(to: convert(event.locationInWindow, from: nil).x, isDone: true)
        dragged = nil
    }
    /// The place it had when it was pressed counts, also if the page changes with what is being dragged.
    private func drag(to x: CGFloat, isDone: Bool) {
        guard let dragged else { return }
        let track = dragged.rect.insetBy(dx: 7, dy: 0)
        dragged.part.drag?(Double(min(1, max(0, (x - track.minX) / track.width))), isDone)
    }
    override func pressedNothing(_ event: NSEvent) { window?.makeFirstResponder(nil) }

    // MARK: Typing

    private func edit(_ line: String, _ part: Int) {
        finishEditing()
        guard let (one, _) = find(line, part), case .field(let text, let hint, _) = one.kind else { return }
        let field = NSTextField.plain(look, text, hint: hint)
        field.delegate = self
        field.setAccessibilityLabel(one.name)
        editing = (field, line, part)
        addSubview(field)
        placeField()
        field.takeKeys(look)
        needsDisplay = true
    }
    var isEditing: Bool { editing != nil }
    private func placeField() {
        guard let editing, let (_, rect) = find(editing.line, editing.part) else { return }
        editing.field.font = look.lines.font(.normal)
        editing.field.textColor = look.palette[.text].nsColor
        editing.field.place(in: rect.insetBy(dx: 8, dy: 0))
    }
    /// What was typed counts, as after a click somewhere else. false if it can't be used; the field stays then.
    @discardableResult func finishEditing() -> Bool {
        guard let editing else { return true }
        let text = editing.field.stringValue
        if case .field(let before, _, _)? = find(editing.line, editing.part)?.part.kind, before != text, let why = find(editing.line, editing.part)?.part.typed?(text) {
            complaint = (editing.line, why)
            relayout()
            return false
        }
        stopEditing()
        return true
    }
    func stopEditing() {
        guard let field = editing?.field else { return }
        let had = field.currentEditor() != nil
        (editing, complaint) = (nil, nil)
        field.delegate = nil
        field.removeFromSuperview()
        if had { window?.makeFirstResponder(nil) }
        relayout()
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)): finishEditing()
        case #selector(cancelOperation(_:)): stopEditing()
        case #selector(insertTab(_:)): if finishEditing() { move(line: 1) }
        case #selector(insertBacktab(_:)): if finishEditing() { move(line: -1) }
        default: return false
        }
        return true
    }
    func controlTextDidEndEditing(_ notification: Notification) {
        // The window itself lost the keys, or another field took them.
        guard let editing, notification.object as? NSTextField === editing.field else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let now = self.editing, now.field === editing.field, now.field.currentEditor() == nil else { return }
            if !finishEditing() { stopEditing() }
        }
    }

    // MARK: Keys

    /// Goes to the next line that has something to press. false if there is none.
    @discardableResult func move(line step: Int) -> Bool {
        let lines = placed.filter { !$0.parts.isEmpty }
        guard !lines.isEmpty else { return false }
        let now = lines.firstIndex { $0.line.id == focus?.line }
        let next = now.map { $0 + step } ?? (step > 0 ? 0 : lines.count - 1)
        guard now == nil || lines.indices.contains(next) || abs(step) > 1 else { return false }
        let line = lines[min(lines.count - 1, max(0, next))]
        // Where one comes to a choice, the part that is on is the one to begin from.
        let isOn = line.parts.firstIndex { if case .segment(_, true) = $0.part.kind { return true }; return false }
        focus = (line.line.id, isOn ?? 0)
        reveal(line.box)
        return true
    }
    func move(part step: Int) {
        guard let focus, let (one, _) = find(focus.line, focus.part) else { return }
        if let change = one.step { return change(step) }
        if find(focus.line, focus.part + step) != nil { self.focus = (focus.line, focus.part + step) }
    }
    func pressFocus() { if let focus { press(focus.line, focus.part) } }
    /// Takes the part away, or puts the line back to its usual value.
    func removeFocus() {
        guard let focus, let (one, rect) = find(focus.line, focus.part) else { return }
        if let remove = one.remove { return remove() }
        if let reset = placed.first(where: { $0.line.id == focus.line })?.line.reset { reset.act(rect) }
    }
    func focus(on line: String, part: Int = 0) { focus = (line, part); rect(of: line).map(reveal) }
    func leaveFocus() { focus = nil }
    private func reveal(_ rect: CGRect) { scrollToVisible(rect.insetBy(dx: 0, dy: -34)) }

    /// What macOS prepares while idle is kept small, as in the list of files.
    override func prepareContent(in rect: NSRect) { super.prepareContent(in: rect.intersection(visibleRect.insetBy(dx: 0, dy: -visibleRect.height / 2))) }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        self.dirty = dirty
        super.draw(dirty)
    }
    private var small: CGFloat { look.radius * 0.7 }

    override func paint(_ p: Painter) {
        for box in boxes {
            p.fill(box.card, .window, radius: look.radius * 1.2)
            guard !box.title.isEmpty else { continue }
            let end = box.card.minX + 4 + p.text(box.title, .small, .muted, x: box.card.minX + 4, middle: box.middle, width: box.card.width - 24)
            if box.open != nil { p.symbol("chevron.right", .muted, at: CGPoint(x: end + 10, y: box.middle), size: 8, bold: true) }
        }
        var number = 0
        for (i, one) in placed.enumerated() {
            defer { number += one.parts.count }
            guard one.box.intersects(dirty) else { continue }
            if i > 0, placed[i - 1].box.maxY == one.box.minY { p.fill(CGRect(x: one.box.minX + SettingsList.inset, y: one.box.minY, width: one.box.width - SettingsList.inset, height: 1), .line, opacity: 0.5) }
            draw(one, number, p)
        }
    }

    private func draw(_ one: Placed, _ number: Int, _ p: Painter) {
        let step = fontSize + 6, textHeight = CGFloat(one.title.count) * step + CGFloat(one.help.count) * (step - 1), isWrong = one.line.isWarning || complaint?.line == one.line.id
        if one.line.isDim { p.context.saveGState(); p.context.setAlpha(0.5) }
        let isBelow = one.parts.contains { $0.rect.minY > one.box.minY + textHeight }
        var y = one.box.minY + (isBelow ? 10 : ((one.box.height - textHeight) / 2).rounded()) + step / 2
        for text in one.title { p.text(text, .normal, .text, x: one.box.minX + SettingsList.inset, middle: y, width: one.textWidth); y += step }
        if one.line.isDim { p.context.restoreGState() }
        for text in one.help { p.text(text, .small, isWrong ? .warning : .muted, x: one.box.minX + SettingsList.inset, middle: y - 1, width: one.textWidth); y += step - 1 }
        if one.line.isDim { p.context.saveGState(); p.context.setAlpha(0.5) }
        segments(one, p)
        for (i, part) in one.parts.enumerated() { draw(part.part.kind, part.rect, isLit: hovered == number + i, isEdited: editing.map { $0.line == one.line.id && $0.part == i } ?? false, p) }
        if one.line.isDim { p.context.restoreGState() }
        if let focus, focus.line == one.line.id, one.parts.indices.contains(focus.part), editing == nil {
            p.frame(one.parts[focus.part].rect.insetBy(dx: -3, dy: -3), .accent, radius: small + 3, width: 1.5)
        }
    }

    /// One field behind all the parts of a choice that stand in the same row.
    private func segments(_ one: Placed, _ p: Painter) {
        var rows: [CGFloat: CGRect] = [:]
        for (part, rect) in one.parts { if case .segment = part.kind { rows[rect.minY] = rows[rect.minY].map { $0.union(rect) } ?? rect } }
        for rect in rows.values { p.fill(rect, .field, radius: small) }
    }

    private func draw(_ kind: Part.Kind, _ r: CGRect, isLit: Bool, isEdited: Bool, _ p: Painter) {
        func label(_ text: String, _ role: Palette.Role) { p.text(text, .normal, role, x: r.midX - min(wide(text, .normal), r.width - 12) / 2, middle: r.midY, width: r.width - 10) }
        switch kind {
        case .flag(let isOn):
            let track = CGRect(x: r.minX, y: r.midY - 11, width: r.width, height: 22)
            p.fill(track, isOn ? .accent : .field, radius: min(11, look.radius * 1.1))
            if !isOn { p.frame(track, isLit ? .muted : .line, radius: min(11, look.radius * 1.1)) }
            p.fill(CGRect(x: isOn ? track.maxX - 19 : track.minX + 3, y: track.minY + 3, width: 16, height: 16), isOn ? .on_accent : .muted, radius: min(8, look.radius * 0.8))
        case .segment(let text, let isOn):
            if isOn { p.fill(r.insetBy(dx: 2, dy: 2), .accent, radius: max(0, small - 2)) } else if isLit { p.fill(r.insetBy(dx: 2, dy: 2), .line, radius: max(0, small - 2)) }
            label(text, isOn ? .on_accent : .text)
        case .choice(let text):
            p.fill(r, isLit ? .line : .field, radius: small)
            p.text(text, .normal, .text, x: r.minX + 12, middle: r.midY, width: r.width - 38)
            p.symbol("chevron.up.chevron.down", .muted, at: CGPoint(x: r.maxX - 14, y: r.midY), size: 9, bold: true)
        case .chip(let text, let isOn):
            p.fill(r, isOn ? .selection : .field, radius: small)
            if isLit { p.frame(r, isOn ? .accent : .muted, radius: small) }
            label(text, isOn ? .on_selection : .muted)
        case .button(let text):
            p.fill(r, isLit ? .line : .field, radius: small)
            label(text, .text)
        case .keys(let text, let isWaiting):
            p.fill(r, isWaiting ? .selection : isLit ? .line : .field, radius: small)
            if isWaiting { p.frame(r, .accent, radius: small, width: 1.5) }
            label(text, isWaiting ? .on_selection : .text)
        case .slider(let part):
            let track = CGRect(x: r.minX + 7, y: r.midY - 2, width: r.width - 14, height: 4), x = track.minX + track.width * min(1, max(0, part))
            p.fill(track, .line, radius: 2)
            p.fill(CGRect(x: track.minX, y: track.minY, width: x - track.minX, height: 4), .accent, radius: 2)
            p.fill(CGRect(x: x - 7, y: r.midY - 7, width: 14, height: 14), .accent, radius: min(7, look.radius))
        case .field(let text, let hint, _):
            p.fill(r, .field, radius: small)
            if isEdited { p.frame(r, .accent, radius: small, width: 1.5) } else {
                if isLit { p.frame(r, .muted, radius: small) }
                p.text(text.isEmpty ? hint : text, .normal, text.isEmpty ? .muted : .text, x: r.minX + 10, middle: r.midY, width: r.width - 18, cutMiddle: true)
            }
        case .add:
            if isLit { p.fill(r, .field, radius: small) }
            p.symbol("plus", isLit ? .text : .muted, at: CGPoint(x: r.midX, y: r.midY), size: 11, bold: true)
        case .reset:
            if isLit { p.fill(r, .field, radius: small) }
            p.symbol("arrow.uturn.backward", .accent, at: CGPoint(x: r.midX, y: r.midY), size: 11)
        case .more(let text, let isOpen):
            let role: Palette.Role = isLit ? .text : .accent
            p.symbol(isOpen ? "chevron.up" : "chevron.down", role, at: CGPoint(x: r.minX + SettingsList.inset + 5, y: r.midY), size: 9, bold: true)
            p.text(text, .normal, role, x: r.minX + SettingsList.inset + 17, middle: r.midY)
        }
    }
}
