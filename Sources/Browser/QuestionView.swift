import AppKit
import BrowserCore
import FileWorker

/// A question in the middle of the window, with an answer for each key. It is also the place where a new name is typed.
@MainActor final class QuestionView: ZonedView, NSTextFieldDelegate {
    struct Answer {
        let title: String
        /// As in the settings: "r", "return", "escape".
        let key: String
        /// False if it can't be given yet; the question stays.
        var check: (QuestionView) -> Bool = { _ in true }
        /// Gets the question, unless it was never seen.
        let action: (QuestionView?) -> Void
    }
    /// One way to do what is asked: a kind of archive, or a template to begin with.
    struct Way {
        let title: String
        /// What the chosen one is good for.
        var note = ""
        /// The name it puts into the field, unless one of the user's own is there.
        var name: String?
        /// What the answer needs to know of it.
        var value: String?
    }
    struct Content {
        var title: String
        /// Pairs such as ("Here", "12 KB, yesterday"); without the first one a plain line.
        var lines: [(name: String, text: String)] = []
        /// The first one is the one that Return gives.
        var answers: [Answer]
        /// Nil if there is nothing to type.
        var field: (text: String, hint: String)?
        /// What is typed isn't shown.
        var isSecret = false
        /// Ways to do it, below the field.
        var ways: [Way] = []
        /// "The same for all that follow", if more may follow.
        var forAll = false
        /// It belongs to a change that is under way, and goes when that is stopped.
        var isOfChange = false

        /// The answer of the Escape key: nothing happens.
        func cancel(_ view: QuestionView?) { answers.first { $0.key == "escape" }?.action(view) }
    }
    /// The window takes the question away and then does what the answer says.
    var onAnswer: (Answer) -> Void = { _ in }
    private func give(_ answer: Answer?) { if let answer, answer.check(self) { onAnswer(answer) } }
    let content: Content
    private(set) var isForAll = false
    /// Some are known only a moment after the question shows. Tab and the arrows go from one to the next.
    var ways: [Way] { didSet { rebuild() } }
    private(set) var way = 0
    var chosen: Way? { ways.indices.contains(way) ? ways[way] : nil }
    private let field: NSTextField
    private func choose(_ i: Int) {
        let before = chosen?.name
        way = i
        if let name = ways[i].name, typed.isEmpty || typed == before {
            field.stringValue = name
            (field.currentEditor() as? NSTextView)?.selectedRange = NSRange(location: 0, length: (Names.split(name, isFolder: false).stem as NSString).length)
            complaint = nil
        }
        rebuild()
    }
    private func step(by d: Int) { choose((way + d + ways.count) % ways.count) }
    var typed: String { field.stringValue }
    /// What is wrong with what was typed.
    var complaint: String? { didSet { rebuild() } }

    init(_ look: Look, _ content: Content) {
        self.content = content
        ways = content.ways
        field = .plain(look, content.field?.text ?? "", hint: content.field?.hint ?? "", isSecret: content.isSecret)
        super.init(look)
        guard content.field != nil else { return }
        field.delegate = self
        addSubview(field)
    }
    required init?(coder: NSCoder) { nil }
    override var look: Look { didSet { field.wear(look, hint: content.field?.hint ?? "") } }

    func takeKeys() {
        guard content.field != nil else { window?.makeFirstResponder(nil); return }
        field.takeKeys(look)
    }
    func controlTextDidChange(_ notification: Notification) {
        if complaint != nil { complaint = nil }
        // An ending that is typed chooses, too.
        if let i = ways.firstIndex(where: { $0.name == nil && typed.lowercased().hasSuffix("." + $0.title) }), i != way { choose(i) }
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)): give(content.answers.first)
        case #selector(cancelOperation(_:)): give(content.answers.first { $0.key == "escape" })
        case #selector(insertTab(_:)) where !ways.isEmpty, #selector(moveDown(_:)) where !ways.isEmpty: step(by: 1)
        case #selector(insertBacktab(_:)) where !ways.isEmpty, #selector(moveUp(_:)) where !ways.isEmpty: step(by: -1)
        default: return false
        }
        return true
    }

    /// True if the key meant something here. A field gets all others.
    func press(_ chord: KeyChord) -> Bool {
        guard content.field == nil else { return false }
        if content.forAll, chord.key == "a", chord.modifiers.isEmpty { isForAll.toggle(); rebuild(); return true }
        if chord.key == "return" { give(content.answers.first) } else if chord.modifiers.isEmpty { give(content.answers.first { $0.key == chord.key }) }
        return true
    }

    // MARK: Drawing

    private var step: CGFloat { look.settings.fontSize + 9 }
    private var width: CGFloat { min(bounds.width - 32, max(460, content.answers.reduce(40) { $0 + answerWidth($1) + 8 })) }
    /// The lines as they are drawn: long ones without a name go on in the next one.
    private var lines: [(name: String, text: String)] {
        let all = content.lines.flatMap { line in line.name.isEmpty ? look.lines.wrapped(line.text, .init(font: .normal, role: .muted), width: width - 48).map { ("", $0) } : [line] }
        // In a small window the answers must stay in sight.
        let room = max(1, Int((bounds.height - top - 12 - rest) / step))
        return all.count <= room ? all : all.prefix(room - 1) + [("", "…")]
    }
    /// Below the bar at the top, or over it where a small window has no room for all lines.
    var shownLines: [String] { lines.map(\.text) }
    private var top: CGFloat { let below: CGFloat = TopBar.height + 8; return bounds.height - below - 12 - rest < step * 4 ? min(below, TopBar.tight) : below }
    /// The height of everything but the lines.
    private var rest: CGFloat {
        var height = 24 + 26 + 20 + 32 + 20 + rowsAbove
        if content.field != nil { height += 44 }
        height += waysHeight
        if content.forAll { height += 32 }
        if complaint != nil { height += step }
        return height
    }
    /// The answers from the right, the first one at the outer end; what has no room there goes into a row above.
    private var places: [(right: CGFloat, row: Int)] {
        var at: CGFloat = 0, row = 0
        return content.answers.map { a in
            let wide = answerWidth(a)
            if at > 0, at + wide > width - 48 { (at, row) = (0, row + 1) }
            defer { at += wide + 8 }
            return (at, row)
        }
    }
    private var rowsAbove: CGFloat { CGFloat(places.last?.row ?? 0) * 40 }
    var box: CGRect {
        let height = rest + CGFloat(lines.count) * step
        return CGRect(x: ((bounds.width - width) / 2).rounded(), y: max(top, ((bounds.height - height) * 0.42).rounded()), width: width, height: height)
    }
    private var fieldBox: CGRect { CGRect(x: box.minX + 24, y: box.minY + 58 + CGFloat(lines.count) * step, width: box.width - 48, height: 32) }
    private func wayWidth(_ title: String) -> CGFloat { min(width - 48, look.lines.line(title, .init(font: .normal, role: .text)).width + 24) }
    /// From the left, in as many rows as they need.
    private var wayPlaces: [(x: CGFloat, row: Int, width: CGFloat)] {
        var x: CGFloat = 0, row = 0
        return ways.map { way in
            let wide = wayWidth(way.title)
            if x > 0, x + wide > width - 48 { (x, row) = (0, row + 1) }
            defer { x += wide + 8 }
            return (x, row, wide)
        }
    }
    /// The rows of the ways and the line below them.
    private var waysHeight: CGFloat { wayPlaces.last.map { CGFloat($0.row + 1) * 34 + 10 + step } ?? 0 }
    private var wayRects: [CGRect] { wayPlaces.map { CGRect(x: box.minX + 24 + $0.x, y: fieldBox.maxY + 12 + CGFloat($0.row) * 34, width: $0.width, height: 28) } }
    private func answerWidth(_ a: Answer) -> CGFloat { look.lines.line(a.title, .init(font: .strong, role: .text)).width + 28 + keyWidth(a) }
    private func keyWidth(_ a: Answer) -> CGFloat { sign(a).isEmpty ? 0 : look.lines.line(sign(a), .init(font: .small, role: .text)).width + 8 }
    /// Its key. Return gives the first one, whatever its own key is.
    private func sign(_ a: Answer) -> String {
        let own = KeyChord(a.key)?.symbols ?? ""
        return a.title == content.answers.first?.title && a.key != "return" ? own + " " + KeyChord("return")!.symbols : own
    }
    private var answers: [CGRect] {
        let box = box
        return zip(content.answers, places).map { a, place in
            let width = answerWidth(a)
            return CGRect(x: box.maxX - 24 - place.right - width, y: box.maxY - 52 - CGFloat(place.row) * 40, width: width, height: 32)
        }
    }
    private var forAll: CGRect { CGRect(x: box.minX + 20, y: box.maxY - 86 - rowsAbove, width: box.width - 40, height: 26) }

    override func makeZones() -> [Zone] {
        field.place(in: fieldBox.insetBy(dx: 10, dy: 0))
        var zones = zip(content.answers, answers).map { a, rect in Zone(rect: rect, name: a.title, action: { [weak self] in self?.give(a) }) }
        zones += zip(ways, wayRects).enumerated().map { i, pair in Zone(rect: pair.1, name: pair.0.title, isOn: i == way, tip: pair.0.note.isEmpty ? nil : pair.0.note, action: { [weak self] in self?.choose(i) }) }
        if content.forAll { zones.append(Zone(rect: forAll, name: "The same for all that follow", isOn: isForAll, action: { [weak self] in self?.isForAll.toggle(); self?.rebuild() })) }
        return zones
    }

    override func paint(_ p: Painter) {
        p.fill(bounds, .window, opacity: 0.6)
        p.fill(box, .panel, radius: look.radius * 1.2)
        p.frame(box, .line, radius: look.radius * 1.2)
        let box = box, left = box.minX + 24, width = box.width - 48
        p.text(content.title, .strong, .text, x: left, middle: box.minY + 32, width: width, cutMiddle: true)
        var y = box.minY + 58
        let names = content.lines.map { look.lines.line($0.name, .init(font: .normal, role: .muted)).width }.max() ?? 0
        for line in lines {
            p.text(line.name, .normal, .muted, x: left, middle: y)
            let x = line.name.isEmpty ? left : left + names + 14
            p.text(line.text, .normal, line.name.isEmpty ? .muted : .text, x: x, middle: y, width: box.maxX - 24 - x, cutMiddle: true)
            y += step
        }
        if content.field != nil {
            p.fill(fieldBox, .field, radius: look.radius * 0.7)
            if let complaint { p.text(complaint, .normal, .warning, x: left, middle: fieldBox.maxY + waysHeight + 16, width: width) }
        }
        for (i, (each, rect)) in zip(ways, wayRects).enumerated() {
            let isOn = i == way
            p.fill(rect, isOn ? .selection : hovered == answers.count + i ? .line : .field, radius: look.radius * 0.7)
            if isOn { p.frame(rect, .accent, radius: look.radius * 0.7) }
            p.text(each.title, .normal, isOn ? .on_selection : .text, x: rect.minX + 12, middle: rect.midY, width: rect.width - 24, cutMiddle: true)
        }
        if let last = wayRects.last {
            let middle = last.maxY + 8 + step / 2
            p.text(chosen?.note ?? "", .small, .muted, x: left, middle: middle, width: width - 90)
            p.text("tab changes", .small, .muted, x: box.maxX - 24, middle: middle, fromRight: true)
        }
        if content.forAll {
            let mark = CGRect(x: forAll.minX + 4, y: forAll.midY - 8, width: 16, height: 16)
            p.fill(mark, isForAll ? .accent : .field, radius: 4)
            if isForAll { p.symbol("checkmark", .on_accent, at: CGPoint(x: mark.midX, y: mark.midY), size: 9, bold: true) }
            let end = mark.maxX + 10 + p.text("The same for all that follow", .normal, .text, x: mark.maxX + 10, middle: forAll.midY)
            p.text("a", .small, .muted, x: end + 8, middle: forAll.midY)
        }
        for (i, (a, rect)) in zip(content.answers, answers).enumerated() {
            let isMain = i == 0
            p.fill(rect, isMain ? .accent : hovered == i ? .line : .field, radius: look.radius * 0.7)
            let end = rect.minX + 14 + p.text(a.title, .strong, isMain ? .on_accent : .text, x: rect.minX + 14, middle: rect.midY)
            p.text(sign(a), .small, isMain ? .on_accent : .muted, x: end + 8, middle: rect.midY)
        }
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { content.title + ". " + content.lines.map { ($0.name + " " + $0.text).trimmingCharacters(in: .whitespaces) }.joined(separator: ". ") }
}
