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
            case swatch(RGBA, isOn: Bool), palette(PalettePair, String, isOn: Bool)
            /// Shows itself only while the pointer or the keys are on its line; its room is always there.
            case add(String)
            /// A line without anything of its kind.
            case none
            case reset, more(String, isOpen: Bool)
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
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }
    required init?(coder: NSCoder) { nil }

    // MARK: Places

    private static let side: CGFloat = 26, inset: CGFloat = 14, resetWidth: CGFloat = 30, gap: CGFloat = 8
    private var fontSize: CGFloat { look.settings.fontSize }
    private var partHeight: CGFloat { (fontSize + 15).rounded() }
    private func wide(_ text: String, _ font: TextFont) -> CGFloat { look.lines.line(text, .init(font: font, role: .text)).width.rounded(.up) }

    private func width(_ kind: Part.Kind, _ room: CGFloat) -> CGFloat {
        switch kind {
        case .palette:
            let columns = max(2, (room / 150).rounded(.down))
            return ((room - (columns - 1) * SettingsList.gap * 1.5) / columns).rounded(.down)
        case .swatch: return 24
        case .flag: return 38
        case .segment(let text, _): return wide(text, .normal) + 24
        case .choice(let text): return wide(text, .normal) + 42
        case .chip(let text, _): return wide(text, .normal) + 24
        case .button(let text): return wide(text, .normal) + 26
        case .keys(let text, _): return max(partHeight, wide(text, .normal) + 18)
        case .slider: return 150
        case .field(_, _, let width): return width
        case .add(let text): return wide(text, .normal) + 26
        case .none: return wide("None", .normal) + 18
        case .reset: return partHeight
        case .more: return 0
        }
    }

    private func height(_ kind: Part.Kind) -> CGFloat { if case .palette = kind { return 66 + fontSize + 14 }; return partHeight }

    /// Two keys of a line are two ways, not one long key; so there is a word between them.
    private var orWidth: CGFloat { wide("or", .small) + 14 }
    private func isKeys(_ kind: Part.Kind) -> Bool { if case .keys = kind { return true }; return false }

    /// Parts beside each other, in as many rows as they need.
    private func flow(_ parts: [Part], _ room: CGFloat) -> (rects: [CGRect], width: CGFloat, height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, widest: CGFloat = 0, rects: [CGRect] = []
        for (i, part) in parts.enumerated() {
            // The word stands before the second key, also when that one begins a new row.
            let or = i > 0 && isKeys(part.kind) && isKeys(parts[i - 1].kind) ? orWidth : 0
            let w = min(room - or, width(part.kind, room)), high = height(part.kind)
            var joins = false, gap = SettingsList.gap
            if case .palette = part.kind { gap *= 1.5 }
            if i > 0, case .segment = part.kind, case .segment = parts[i - 1].kind { joins = true }
            if or > 0 { gap = or }
            if x > 0 { x += joins ? 0 : gap }
            if x > 0, x + w > room { x = or; y += high + 6 }
            rects.append(CGRect(x: x, y: y, width: w, height: high))
            x += w
            widest = max(widest, x)
        }
        return (rects, widest, rects.last?.maxY ?? 0)
    }

    private func place(_ line: Line, _ y: CGFloat) -> Placed {
        let left = SettingsList.side + SettingsList.inset, right = bounds.width - SettingsList.side - SettingsList.inset, step = fontSize + 6
        if line.parts.count == 1, case .more = line.parts[0].kind {
            let box = CGRect(x: SettingsList.side, y: y, width: bounds.width - 2 * SettingsList.side, height: partHeight + 10)
            return Placed(line: line, box: box, title: [], help: [], textWidth: 0, parts: [(line.parts[0], box)])
        }
        let room = max(40, right - left - SettingsList.resetWidth), text = complaint?.line == line.id ? complaint!.text : line.help
        let titleStyle = TextLines.Style(font: .normal, role: .text), helpStyle = TextLines.Style(font: .small, role: .muted)
        var flowed = flow(line.parts, room)
        // A longer explanation is not squeezed into a narrow column beside the parts.
        let textNeeds = max(line.title.isEmpty ? 0 : wide(line.title, .normal), text.isEmpty ? 0 : min(170, wide(text, .small)))
        // Beside the title if both fit, or else below it.
        let isBeside = line.parts.isEmpty || flowed.height == partHeight && flowed.width + 20 + min(textNeeds, room * 0.6) <= room
        // Below the title nothing is in the way of the button that takes a change back.
        if !isBeside { flowed = flow(line.parts, line.isTight ? room : right - left) }
        // In a long list the parts stay at the right, one below the other.
        if !isBeside, line.isTight {
            let ends = Dictionary(flowed.rects.map { ($0.minY, $0.maxX) }, uniquingKeysWith: max)
            flowed.rects = flowed.rects.map { $0.offsetBy(dx: room - ends[$0.minY]!, dy: 0) }
        }
        let textWidth = max(40, isBeside && !line.parts.isEmpty ? room - flowed.width - 20 : room)
        let title = line.title.isEmpty ? [] : look.lines.wrapped(line.title, titleStyle, width: textWidth), help = text.isEmpty ? [] : look.lines.wrapped(text, helpStyle, width: textWidth)
        let textHeight = CGFloat(title.count) * step + CGFloat(help.count) * (step - 1)
        let height = isBeside ? max(textHeight, partHeight) + (line.isTight ? 8 : 16) : textHeight + flowed.height + (line.isTight ? 20 : 28)
        let dx = isBeside ? left + room - flowed.width : left, dy = isBeside ? y + ((height - partHeight) / 2).rounded() : y + textHeight + (line.isTight ? 12 : 18)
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
            case .flag(let on), .segment(_, let on), .chip(_, let on), .swatch(_, let on), .palette(_, _, let on): isOn = on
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

    /// The line under the pointer.
    private(set) var pointed: String? { didSet { if pointed != oldValue { needsDisplay = true } } }
    private func point(at place: CGPoint?) { pointed = place.flatMap { place in placed.first { $0.box.contains(place) }?.line.id } }
    override func mouseMoved(with event: NSEvent) { super.mouseMoved(with: event); point(at: convert(event.locationInWindow, from: nil)) }
    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); point(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); point(at: nil) }
    /// The pointer rests while the page moves under it.
    @objc private func scrolled() { if pointed != nil, let window { point(at: convert(window.mouseLocationOutsideOfEventStream, from: nil)) } }

    func showsAdding(_ line: String) -> Bool { pointed == line || focus?.line == line }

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
        // A field with something that can't be used stays the one that is open.
        guard finishEditing() else { return }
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
        if abs(step) == 1, moveInside(step) { return true }
        let lines = placed.filter { !$0.parts.isEmpty }
        guard !lines.isEmpty else { return false }
        let now = lines.firstIndex { $0.line.id == focus?.line }
        let next = now.map { $0 + step } ?? (step > 0 ? step - 1 : lines.count + step)
        guard now == nil || lines.indices.contains(next) || abs(step) > 1 else { return false }
        let line = lines[min(lines.count - 1, max(0, next))]
        // Where one comes to a choice, the part that is on is the one to begin from.
        let isOn = line.parts.firstIndex { switch $0.part.kind { case .segment(_, true), .palette(_, _, true): true; default: false } }
        focus = (line.line.id, isOn ?? first(of: line.line.id))
        reveal(line.box)
        return true
    }
    /// Parts that stand in several rows are gone through row by row. false if there is no other row that way.
    private func moveInside(_ step: Int) -> Bool {
        guard let focus, let (_, now) = find(focus.line, focus.part), let line = placed.first(where: { $0.line.id == focus.line }) else { return false }
        let others = line.parts.prefix(line.line.parts.count).enumerated().filter { CGFloat(step) * ($1.rect.minY - now.minY) > 0 }
        guard let row = others.map(\.element.rect.minY).min(by: { abs($0 - now.minY) < abs($1 - now.minY) }),
              let next = others.filter({ $0.element.rect.minY == row }).min(by: { abs($0.element.rect.midX - now.midX) < abs($1.element.rect.midX - now.midX) }) else { return false }
        self.focus = (focus.line, next.offset)
        reveal(next.element.rect)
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
    func focus(on line: String, part: Int? = nil) { focus = (line, part ?? first(of: line)); rect(of: line).map(reveal) }
    /// Where one begins in a line: at what it has, not at what could be added.
    private func first(of line: String) -> Int { parts(of: line).firstIndex { if case .add = $0.part.kind { false } else { true } } ?? 0 }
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
        var y = one.box.minY + (isBelow ? (one.line.isTight ? 8 : 10) : ((one.box.height - textHeight) / 2).rounded()) + step / 2
        for text in one.title { p.text(text, .normal, .text, x: one.box.minX + SettingsList.inset, middle: y, width: one.textWidth); y += step }
        if one.line.isDim { p.context.restoreGState() }
        for text in one.help { p.text(text, .small, isWrong ? .warning : .muted, x: one.box.minX + SettingsList.inset, middle: y - 1, width: one.textWidth); y += step - 1 }
        if one.line.isDim { p.context.saveGState(); p.context.setAlpha(0.5) }
        segments(one, p)
        for (i, part) in one.parts.enumerated() {
            if case .add = part.part.kind, !showsAdding(one.line.id) { continue }
            if i > 0, isKeys(part.part.kind), isKeys(one.parts[i - 1].part.kind) { p.text("or", .small, .muted, x: part.rect.minX - orWidth + 7, middle: part.rect.midY) }
            draw(part.part.kind, part.rect, isLit: hovered == number + i, isEdited: editing.map { $0.line == one.line.id && $0.part == i } ?? false, p)
        }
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

    /// A small window in these colours, light at the left and dark at the right.
    private func draw(_ pair: PalettePair, _ r: CGRect, isOn: Bool, isLit: Bool, _ p: Painter) {
        p.context.saveGState()
        // A little smaller than the frame, or else the colours shine through at its corners.
        p.context.addPath(Painter.rounded(r.insetBy(dx: 0.5, dy: 0.5), look.radius))
        p.context.clip()
        for (palette, x) in [(pair.light, r.minX), (pair.dark, r.midX)] {
            func fill(_ rect: CGRect, _ role: Palette.Role, _ radius: CGFloat = 0) {
                p.context.setFillColor(palette[role].cgColor)
                p.context.addPath(Painter.rounded(rect, radius))
                p.context.fillPath()
            }
            let half = CGRect(x: x, y: r.minY, width: r.width / 2, height: r.height), left = x + 9
            fill(half, .panel)
            fill(CGRect(x: x, y: r.minY, width: half.width, height: 13), .window)
            fill(CGRect(x: left, y: r.minY + 4.5, width: 16, height: 4), .accent, 2)
            // Three rows with an icon and a name, one of them selected.
            fill(CGRect(x: x + 5, y: r.minY + 30, width: half.width - 10, height: 13), .selection, 4)
            for (i, name) in [Palette.Role.text, .on_selection, .muted].enumerated() {
                let middle = r.minY + 23 + CGFloat(i) * 13.5
                fill(CGRect(x: left, y: middle - 3.5, width: 8, height: 7), i == 2 ? .file : .folder, 2)
                fill(CGRect(x: left + 13, y: middle - 1.5, width: (half.width - 32) * [0.8, 0.95, 0.6][i], height: 3), name, 1.5)
            }
        }
        p.context.restoreGState()
        p.frame(r, isOn ? .accent : isLit ? .muted : .line, radius: look.radius, width: isOn ? 2 : 1)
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
        case .swatch(let color, let isOn):
            let circle = CGRect(x: r.midX - 10, y: r.midY - 10, width: 20, height: 20)
            p.context.setFillColor(color.cgColor)
            p.context.addPath(Painter.rounded(circle, min(10, look.radius)))
            p.context.fillPath()
            p.frame(circle, .line, radius: min(10, look.radius), width: 1)
            if isOn || isLit { p.frame(circle.insetBy(dx: -3, dy: -3), isOn ? .text : .muted, radius: min(13, look.radius * 1.3), width: 1.5) }
        case .palette(let pair, let name, let isOn):
            draw(pair, CGRect(x: r.minX, y: r.minY, width: r.width, height: 66), isOn: isOn, isLit: isLit, p)
            p.text(name, isOn ? .strong : .normal, .text, x: r.minX + 2, middle: r.minY + 66 + (fontSize + 14) / 2, width: r.width - 4)
        case .add(let text):
            if isLit { p.fill(r, .line, radius: small) } else { p.frame(r, .line, radius: small) }
            label(text, isLit ? .text : .muted)
        case .none:
            if isLit { p.fill(r, .field, radius: small) }
            label("None", .muted)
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
