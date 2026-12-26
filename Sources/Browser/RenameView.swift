import AppKit
import BrowserCore
import FileWorker

/// The names that are being renamed, and what is around them.
struct RenameItems: Sendable {
    let folder: String
    let paths: [String]
    let items: [RenameRule.Item]
}

/// "Rename many": what to do with the names, and below each old name the new one while it is being typed.
@MainActor final class RenameView: ZonedView, NSTextFieldDelegate {
    let renaming: RenameItems
    private(set) var rule = RenameRule()
    private(set) var preview = RenameRule.Preview()
    /// Nil if it was left as it is.
    var onDone: ([Renaming]?) -> Void = { _ in }
    private let find, with, added, base, start, width: NSTextField
    /// The first line in view.
    private(set) var top = 0
    private var wheel: CGFloat = 0
    private var computing: StopSign?
    /// Return was pressed while the names were still being worked out.
    private var isWanted = false
    private let folder: FolderNames
    private static let queue = DispatchQueue(label: "names", qos: .userInitiated)

    /// The other names in the folder, read once, on the queue only.
    private final class FolderNames: @unchecked Sendable {
        private var known: (others: [String], ignoresCase: Bool)?
        func of(_ renaming: RenameItems) -> (others: [String], ignoresCase: Bool) {
            if let known { return known }
            let listing = try? FolderReader.read(renaming.folder), mine = Set(renaming.items.map(\.name))
            let others = (0..<(listing?.count ?? 0)).map { listing!.name($0) }.filter { !mine.contains($0) }
            let found = (others, AskDisk.ignoresCase(renaming.folder))
            known = found
            return found
        }
    }

    init(_ look: Look, _ renaming: RenameItems) {
        self.renaming = renaming
        folder = FolderNames()
        find = .plain(look, "", hint: "Find")
        with = .plain(look, "", hint: "Replace with")
        added = .plain(look, "", hint: "Text to add")
        base = .plain(look, "", hint: "Name (leave empty to keep the original)")
        start = .plain(look, "1", hint: "Start")
        width = .plain(look, "1", hint: "Digits")
        super.init(look)
        for field in [find, with, added, base, start, width] {
            field.delegate = self
            addSubview(field)
        }
        compute()
    }
    required init?(coder: NSCoder) { nil }
    override var look: Look { didSet { for field in [find, with, added, base, start, width] { field.wear(look, hint: field.accessibilityLabel() ?? "") } } }

    // MARK: What is wanted

    static let ways: [(RenameRule.Way, String)] = [(.replace, "Replace Text"), (.add, "Add"), (.number, "Number"), (.letters, "Case"), (.date, "Date")]
    private static let letters: [(RenameRule.Letters, String)] = [(.lower, "lowercase"), (.upper, "UPPERCASE"), (.words, "Title Case")]
    private var fields: [NSTextField] {
        switch rule.way {
        case .replace: return [find, with]
        case .add: return [added]
        case .number: return [base, start, width]
        case .letters, .date: return []
        }
    }
    func takeKeys() {
        if let field = fields.first { field.takeKeys(look) } else { window?.makeFirstResponder(nil) }
    }
    func change(_ change: (inout RenameRule) -> Void) {
        let way = rule.way, before = rule
        change(&rule)
        guard rule != before else { return }
        rebuild()
        if rule.way != way { takeKeys() }
        compute()
    }
    private func compute() {
        computing?.raise()
        let stop = StopSign(), rule = rule, renaming = renaming, folder = folder
        computing = stop
        Work.begin()
        RenameView.queue.async {
            // One that is overtaken by further typing is not worked out.
            var preview: RenameRule.Preview?
            if !stop.isUp {
                let there = folder.of(renaming)
                preview = rule.preview(renaming.items, others: there.others, ignoresCase: there.ignoresCase, goOn: { !stop.isUp }) { new, old in
                    if new.hasPrefix("."), !old.hasPrefix(".") { return "it would become hidden" }
                    return Names.check(new, was: old)?.reason
                }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    Work.end()
                    guard let self, !stop.isUp, let preview else { return }
                    self.show(preview)
                }
            }
        }
    }
    private func show(_ new: RenameRule.Preview) {
        preview = new
        computing = nil
        // What can't be done is brought into view, or else what changes.
        let inView = top..<min(new.rows.count, top + count)
        let first = new.problems > 0 ? new.rows.firstIndex { $0.problem != nil } : new.rows.firstIndex(where: \.isChanged)
        let isSeen = inView.contains { new.problems > 0 ? new.rows[$0].problem != nil : new.rows[$0].isChanged }
        if let first, !isSeen { top = first }
        rebuild()
        if isWanted { isWanted = false; finish() }
    }
    func finish() {
        guard computing == nil else { isWanted = true; return }
        guard preview.isReady else { return }
        onDone(zip(renaming.paths, preview.rows).filter { $0.1.isChanged }.map { Renaming($0.0, to: $0.1.new) })
    }

    // MARK: Keys

    func controlTextDidChange(_ notification: Notification) {
        change { rule in
            rule.find = find.stringValue
            rule.with = with.stringValue
            rule.added = added.stringValue
            rule.base = base.stringValue
            rule.start = max(0, min(1_000_000_000, Int(start.stringValue) ?? 1))
            rule.width = max(1, min(12, Int(width.stringValue) ?? 1))
        }
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)): finish()
        case #selector(cancelOperation(_:)): onDone(nil)
        case #selector(insertTab(_:)): next(control, 1)
        case #selector(insertBacktab(_:)): next(control, -1)
        case #selector(moveDown(_:)): scroll(1)
        case #selector(moveUp(_:)): scroll(-1)
        case #selector(pageDown(_:)), #selector(scrollPageDown(_:)): scroll(count)
        case #selector(pageUp(_:)), #selector(scrollPageUp(_:)): scroll(-count)
        default: return false
        }
        return true
    }
    private func next(_ field: NSControl, _ step: Int) {
        let all = fields
        guard let i = all.firstIndex(where: { $0 === field }) else { return }
        all[(i + step + all.count) % all.count].takeKeys(look)
    }
    /// True if the key meant something here. A field gets all others.
    func press(_ chord: KeyChord) -> Bool {
        if chord.modifiers == .command {
            if let n = Int(chord.key), RenameView.ways.indices.contains(n - 1) { change { $0.way = RenameView.ways[n - 1].0 }; return true }
            if chord.key == "e" { change { $0.changesEnding.toggle() }; return true }
            if chord.key == "b", [.add, .number, .date].contains(rule.way) { change { $0.isBefore.toggle() }; return true }
            if chord.key == "p", rule.way == .replace { change { $0.isPattern.toggle() }; return true }
        }
        guard fields.isEmpty, chord.modifiers.isEmpty else { return false }
        let all = RenameView.letters.map(\.0), i = all.firstIndex(of: rule.letters)!
        switch chord.key {
        case "return": finish()
        case "escape": onDone(nil)
        case "left" where rule.way == .letters: change { $0.letters = all[max(0, i - 1)] }
        case "right" where rule.way == .letters: change { $0.letters = all[min(all.count - 1, i + 1)] }
        case "up": scroll(-1)
        case "down": scroll(1)
        default: break
        }
        return true
    }
    private func scroll(_ step: Int) {
        let new = max(0, min(preview.rows.count - count, top + step))
        guard new != top else { return }
        top = new
        rebuild()
    }
    override func scrollWheel(with event: NSEvent) {
        wheel -= event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / line : event.scrollingDeltaY
        let step = Int(wheel)
        wheel -= CGFloat(step)
        scroll(step)
    }

    // MARK: Drawing

    private var line: CGFloat { look.settings.fontSize + 13 }
    private var box: CGRect {
        let wide = min(bounds.width - 32, 760), y = head
        let high = min(bounds.height - y - 16, listTop - y + CGFloat(max(3, renaming.items.count)) * line + 70)
        return CGRect(x: ((bounds.width - wide) / 2).rounded(), y: y, width: wide, height: high)
    }
    /// Over the bar at the top where a small window has no room for the names.
    private var head: CGFloat { let below: CGFloat = TopBar.height + 8; return bounds.height - below - 16 - 172 - 62 < line * 3 ? min(below, TopBar.tight) : below }
    private var listTop: CGFloat { head + 172 }
    private var list: CGRect { CGRect(x: box.minX + 12, y: listTop, width: box.width - 24, height: max(0, box.maxY - 62 - listTop)) }
    /// As many lines as there is room for.
    private var count: Int { max(1, Int(list.height / line)) }

    private struct Pill { let title: String, sign: String, rect: CGRect, isOn: Bool; let action: () -> Void }
    private func pillWidth(_ title: String, _ sign: String) -> CGFloat {
        look.lines.line(title, .init(font: .normal, role: .text)).width + (sign.isEmpty ? 24 : look.lines.line(sign, .init(font: .small, role: .muted)).width + 30)
    }
    private func sign(_ chord: String) -> String { KeyChord(chord)!.spelled }
    private var pills: [Pill] {
        var all: [Pill] = [], x = box.minX + 20
        func add(_ title: String, _ key: String, _ y: CGFloat, _ isOn: Bool, _ action: @escaping (inout RenameRule) -> Void) {
            let sign = key.isEmpty ? "" : sign(key), wide = pillWidth(title, sign)
            all.append(Pill(title: title, sign: sign, rect: CGRect(x: x, y: y, width: wide, height: 28), isOn: isOn, action: { [weak self] in self?.change(action); self?.takeKeys() }))
            x += wide + 6
        }
        let isNarrow = box.width < 560
        for (i, way) in RenameView.ways.enumerated() { add(way.1, isNarrow ? "" : "cmd+\(i + 1)", box.minY + 50, rule.way == way.0) { $0.way = way.0 } }
        x = box.minX + 20
        if rule.way == .letters { for (letters, title) in RenameView.letters { add(title, "", box.minY + 90, rule.letters == letters) { $0.letters = letters } } }
        x = box.minX + 20
        let y = box.minY + 132
        if [.add, .number, .date].contains(rule.way) {
            add("Before Name", "", y, rule.isBefore) { $0.isBefore = true }
            add("After Name", isNarrow ? "" : "cmd+b", y, !rule.isBefore) { $0.isBefore = false }
            x += 14
        }
        if rule.way == .replace { add("Regular Expression", "cmd+p", y, rule.isPattern) { $0.isPattern.toggle() } }
        add(isNarrow ? "Extension" : "Include Extension", "cmd+e", y, rule.changesEnding) { $0.changesEnding.toggle() }
        return all
    }
    private var fieldBoxes: [(NSTextField, CGRect)] {
        let x = box.minX + 20, y = box.minY + 90, wide = box.width - 40
        func rect(_ from: CGFloat, _ width: CGFloat) -> CGRect { CGRect(x: x + from, y: y, width: width, height: 30) }
        switch rule.way {
        case .replace: return [(find, rect(0, (wide - 8) / 2)), (with, rect((wide - 8) / 2 + 8, (wide - 8) / 2))]
        case .add: return [(added, rect(0, wide))]
        case .number:
            let label: CGFloat = 44, number: CGFloat = 56, first = wide - 2 * (number + label + 10)
            return [(base, rect(0, first)), (start, rect(first + 10 + label, number)), (width, rect(first + 20 + 2 * label + number, number))]
        case .letters, .date: return []
        }
    }
    private var buttons: (cancel: CGRect, rename: CGRect) {
        let y = box.maxY - 46, rename = pillWidth("Rename", sign("return")) + 8, cancel = pillWidth("Cancel", sign("escape")) + 8
        let right = CGRect(x: box.maxX - 20 - rename, y: y, width: rename, height: 30)
        return (CGRect(x: right.minX - 8 - cancel, y: y, width: cancel, height: 30), right)
    }

    override func makeZones() -> [Zone] {
        let shown = fieldBoxes
        for field in [find, with, added, base, start, width] { field.isHidden = !shown.contains { $0.0 === field } }
        for (field, rect) in shown { field.place(in: rect.insetBy(dx: 10, dy: 0)) }
        top = max(0, min(top, preview.rows.count - count))
        var zones = pills.map { pill in Zone(rect: pill.rect, name: pill.title, isOn: pill.isOn, action: pill.action) }
        zones.append(Zone(rect: buttons.cancel, name: "Cancel", action: { [weak self] in self?.onDone(nil) }))
        zones.append(Zone(rect: buttons.rename, name: "Rename", isEnabled: preview.isReady, action: { [weak self] in self?.finish() }))
        return zones
    }

    /// What says how it stands, at the bottom.
    var summary: (text: String, isWarning: Bool) {
        if let mistake = preview.mistake { return (mistake, true) }
        if preview.problems > 0 { return (preview.problems == 1 ? "1 name is invalid" : "\(Wording.grouped(preview.problems)) names are invalid", true) }
        if preview.changes == 0 { return ("No changes yet", false) }
        return ("\(Wording.grouped(preview.changes)) of \(Wording.grouped(preview.rows.count)) will change", false)
    }

    override func paint(_ p: Painter) {
        p.fill(bounds, .window, opacity: 0.6)
        p.fill(box, .panel, radius: look.radius * 1.2)
        p.frame(box, .line, radius: look.radius * 1.2)
        let box = box, radius = look.radius * 0.7
        let items = renaming.items.count
        p.text(items == 1 ? "Rename “\(renaming.items[0].name)”" : "Rename \(Wording.grouped(items)) items", .strong, .text, x: box.minX + 20, middle: box.minY + 26, width: box.width - 40, cutMiddle: true)
        let pills = pills
        for (i, pill) in pills.enumerated() {
            p.fill(pill.rect, pill.isOn ? .selection : hovered == i ? .line : .field, radius: radius)
            let role: Palette.Role = pill.isOn ? .on_selection : .text
            let end = pill.rect.minX + 12 + p.text(pill.title, .normal, role, x: pill.rect.minX + 12, middle: pill.rect.midY)
            p.text(pill.sign, .small, pill.isOn ? .on_selection : .muted, x: end + 6, middle: pill.rect.midY)
        }
        for (field, rect) in fieldBoxes {
            p.fill(rect, .field, radius: radius)
            if field === start { p.text("from", .normal, .muted, x: rect.minX - 8, middle: rect.midY, fromRight: true) }
            if field === width { p.text("digits", .normal, .muted, x: rect.minX - 8, middle: rect.midY, fromRight: true) }
        }
        if rule.way == .date { p.text("The date each file was last modified, such as 2026-12-24", .normal, .muted, x: box.minX + 20, middle: box.minY + 105, width: box.width - 40) }
        p.fill(CGRect(x: box.minX + 1, y: listTop - 6, width: box.width - 2, height: 1), .line)
        paintList(p)
        p.fill(CGRect(x: box.minX + 1, y: box.maxY - 58, width: box.width - 2, height: 1), .line)
        let (cancel, rename) = buttons, summary = summary
        p.text(summary.text, .normal, summary.isWarning ? .warning : .muted, x: box.minX + 20, middle: rename.midY, width: cancel.minX - box.minX - 30)
        for (rect, title, key, isMain) in [(cancel, "Cancel", "escape", false), (rename, "Rename", "return", true)] {
            let isReady = isMain && preview.isReady
            p.fill(rect, isReady ? .accent : hovered == pills.count && !isMain ? .line : .field, radius: radius)
            let end = rect.minX + 14 + p.text(title, .strong, isReady ? .on_accent : isMain ? .muted : .text, x: rect.minX + 14, middle: rect.midY)
            p.text(sign(key), .small, isReady ? .on_accent : .muted, x: end + 8, middle: rect.midY)
        }
    }

    /// Old names on the left, new ones on the right; only what is different has a ground of its own.
    private func paintList(_ p: Painter) {
        let list = list, column = (list.width - 16 - 28) / 2
        let rows = preview.rows.isEmpty ? renaming.items.map { RenameRule.Row(old: $0.name, new: $0.name) } : preview.rows
        if rows.count > count {
            let high = list.height * CGFloat(count) / CGFloat(rows.count), y = list.minY + (list.height - max(24, high)) * CGFloat(top) / CGFloat(max(1, rows.count - count))
            p.fill(CGRect(x: box.maxX - 8, y: y, width: 4, height: max(24, high)), .line, radius: 2)
        }
        for i in top..<min(rows.count, top + count) {
            let row = rows[i], middle = list.minY + (CGFloat(i - top) + 0.5) * line, left = list.minX + 8, right = left + column + 28
            let (before, old, new, after) = RenameView.difference(row.old, row.new)
            guard row.isChanged else {
                p.text(row.old, .normal, .muted, x: left, middle: middle, width: column, cutMiddle: true)
                if let problem = row.problem { p.text(problem, .small, .warning, x: right, middle: middle, width: column) }
                continue
            }
            paint(p, [before, old, after], .line, .muted, x: left, middle: middle, width: column)
            p.symbol("arrow.right", .muted, at: CGPoint(x: left + column + 12, y: middle), size: 9)
            var room = column
            if let problem = row.problem {
                let wide = min(column * 0.6, look.lines.line(problem, .init(font: .small, role: .warning)).width)
                p.text(problem, .small, .warning, x: list.maxX - 8, middle: middle, width: wide, fromRight: true)
                room -= wide + 12
            }
            paint(p, [before, new, after], .accent, row.problem == nil ? .text : .warning, x: right, middle: middle, width: room)
        }
    }
    /// The beginning and the end that stay, and what is between them in each.
    static func difference(_ old: String, _ new: String) -> (before: String, old: String, new: String, after: String) {
        let a = Array(old), b = Array(new)
        var start = 0, end = 0
        while start < min(a.count, b.count), a[start] == b[start] { start += 1 }
        while end < min(a.count, b.count) - start, a[a.count - 1 - end] == b[b.count - 1 - end] { end += 1 }
        return (String(a[..<start]), String(a[start..<(a.count - end)]), String(b[start..<(b.count - end)]), String(a[(a.count - end)...]))
    }
    /// Beginning, what is different, end. If it is too long, the beginning goes first, so that the difference is seen.
    private func paint(_ p: Painter, _ parts: [String], _ ground: Palette.Role, _ role: Palette.Role, x: CGFloat, middle: CGFloat, width: CGFloat) {
        func wide(_ text: String) -> CGFloat { text.isEmpty ? 0 : look.lines.line(text, .init(font: .normal, role: role)).width }
        var before = parts[0], cut = 0
        while wide(before) + wide(parts[1]) + min(wide(parts[2]), 40) > width, cut < parts[0].count {
            cut += 1
            before = "…" + parts[0].dropFirst(cut)
        }
        var at = x
        for (i, text) in [before, parts[1], parts[2]].enumerated() where !text.isEmpty {
            let room = x + width - at
            guard room > 8 else { break }
            let length = min(room, wide(text))
            if i == 1 { p.fill(CGRect(x: at - 1, y: middle - line / 2 + 3, width: length + 2, height: line - 6), ground, radius: 3, opacity: ground == .accent ? 0.3 : 1) }
            // A long rest keeps its end, where the ending of the name is.
            p.text(text, .normal, role, x: at, middle: middle, width: room, cutMiddle: i == 2)
            at += length
        }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? {
        "Rename Multiple Items. " + summary.text + ". " + preview.rows.prefix(30).filter(\.isChanged).map { "\($0.old) becomes \($0.new)" + ($0.problem.map { ", " + $0 } ?? "") }.joined(separator: ". ")
    }
}
