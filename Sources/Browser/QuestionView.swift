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
        /// Ways to do it, below the field. Tab goes from one to the next. The note says what the chosen one is good for.
        var ways: [(title: String, note: String)] = []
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
    /// Which of the ways is chosen.
    var way = 0 { didSet { rebuild() } }
    private let field: NSTextField
    /// Things to begin with, under the field; the arrows of the field go through them.
    var choices: [(title: String, value: String?)] = [] { didSet { rebuild() } }
    private(set) var chosen = 0
    var choice: String? { choices.indices.contains(chosen) ? choices[chosen].value : nil }
    /// A chosen one gives its name, unless a name of one's own was typed.
    private func choose(_ i: Int) {
        let before = choices[chosen].value == nil ? "" : choices[chosen].title
        chosen = i
        complaint = nil
        guard typed.isEmpty || typed == before else { return }
        field.stringValue = choices[i].value == nil ? "" : choices[i].title
        (field.currentEditor() as? NSTextView)?.selectedRange = NSRange(location: 0, length: (Names.split(field.stringValue, isFolder: false).stem as NSString).length)
    }
    var typed: String { field.stringValue }
    /// What is wrong with what was typed.
    var complaint: String? { didSet { rebuild() } }

    init(_ look: Look, _ content: Content) {
        self.content = content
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
        if let i = content.ways.firstIndex(where: { typed.lowercased().hasSuffix("." + $0.title) }), i != way { way = i }
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)): give(content.answers.first)
        case #selector(cancelOperation(_:)): give(content.answers.first { $0.key == "escape" })
        case #selector(insertTab(_:)) where !content.ways.isEmpty: way = (way + 1) % content.ways.count
        case #selector(insertBacktab(_:)) where !content.ways.isEmpty: way = (way + content.ways.count - 1) % content.ways.count
        case #selector(moveDown(_:)) where !choices.isEmpty, #selector(insertTab(_:)) where !choices.isEmpty: choose((chosen + 1) % choices.count)
        case #selector(moveUp(_:)) where !choices.isEmpty, #selector(insertBacktab(_:)) where !choices.isEmpty: choose((chosen + choices.count - 1) % choices.count)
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
    private var top: CGFloat { TopBar.height + 8 }
    /// The height of everything but the lines.
    private var rest: CGFloat {
        var height = 24 + 26 + 20 + 32 + 20 + rowsAbove
        if content.field != nil { height += 44 }
        if !content.ways.isEmpty { height += 44 + step }
        height += choicesHeight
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
    private func choiceWidth(_ title: String) -> CGFloat { min(width - 48, look.lines.line(title, .init(font: .normal, role: .text)).width + 24) }
    /// From the left, in as many rows as they need.
    private var choicePlaces: [(x: CGFloat, row: Int, width: CGFloat)] {
        var x: CGFloat = 0, row = 0
        return choices.map { c in
            let wide = choiceWidth(c.title)
            if x > 0, x + wide > width - 48 { (x, row) = (0, row + 1) }
            defer { x += wide + 8 }
            return (x, row, wide)
        }
    }
    private var choicesHeight: CGFloat { choicePlaces.last.map { CGFloat($0.row + 1) * 34 + 4 } ?? 0 }
    private var choiceRects: [CGRect] { choicePlaces.map { CGRect(x: box.minX + 24 + $0.x, y: fieldBox.maxY + 12 + CGFloat($0.row) * 34, width: $0.width, height: 28) } }
    private var fieldBox: CGRect { CGRect(x: box.minX + 24, y: box.minY + 58 + CGFloat(lines.count) * step, width: box.width - 48, height: 32) }
    private var ways: [CGRect] {
        var x = fieldBox.minX
        return content.ways.map { way in
            defer { x += wayWidth(way.title) + 8 }
            return CGRect(x: x, y: fieldBox.maxY + 12, width: wayWidth(way.title), height: 28)
        }
    }
    private func wayWidth(_ title: String) -> CGFloat { look.lines.line(title, .init(font: .normal, role: .text)).width + 24 }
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
        zones += zip(content.ways, ways).enumerated().map { i, way in Zone(rect: way.1, name: way.0.title, isOn: i == self.way, tip: way.0.note, action: { [weak self] in self?.way = i }) }
        zones += zip(choices, choiceRects).enumerated().map { i, pair in Zone(rect: pair.1, name: pair.0.title, isOn: i == chosen, action: { [weak self] in self?.choose(i) }) }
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
            if let complaint { p.text(complaint, .normal, .warning, x: left, middle: fieldBox.maxY + 16 + (content.ways.isEmpty ? 0 : 44 + step), width: width) }
            for (i, (choice, rect)) in zip(choices, choiceRects).enumerated() {
                let isLit = hovered.map { zones[$0].rect == rect } ?? false
                p.fill(rect, i == chosen ? .selection : isLit ? .line : .field, radius: look.radius * 0.7)
                if i == chosen { p.frame(rect, .accent, radius: look.radius * 0.7) }
                p.text(choice.title, .normal, i == chosen ? .on_selection : .text, x: rect.minX + 12, middle: rect.midY, width: rect.width - 24, cutMiddle: true)
            }
            if let complaint { p.text(complaint, .normal, .warning, x: left, middle: fieldBox.maxY + choicesHeight + 16, width: width) }
        }
        for (i, (way, rect)) in zip(content.ways, ways).enumerated() {
            let isOn = i == self.way
            if isOn || hovered == answers.count + i { p.fill(rect, isOn ? .selection : .field, radius: look.radius * 0.7) }
            p.text(way.title, .normal, isOn ? .on_selection : .muted, x: rect.minX + 12, middle: rect.midY)
            if isOn { p.text(way.note, .small, .muted, x: left, middle: rect.maxY + 8 + step / 2, width: width) }
        }
        if let last = ways.last { p.text("tab changes", .small, .muted, x: fieldBox.maxX, middle: last.midY, fromRight: true) }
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
