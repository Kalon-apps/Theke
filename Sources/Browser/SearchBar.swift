import AppKit
import BrowserCore

/// Stands above the finds of a search: whether names or texts are looked through, and what else a find must be.
/// What is chosen here is written into the search field, where it can be typed as well.
@MainActor final class SearchBar: ZonedView {
    static let height: CGFloat = 44
    var text = "" { didSet { if text != oldValue { rebuild() } } }
    /// The new text of the search.
    var onChange: (String) -> Void = { _ in }
    var popUp: (NSMenu, NSPoint, NSView) -> Void = { _, _, _ in }

    typealias Choice = (title: String, value: String)
    static let choices: [(key: Query.Key, name: String, all: [Choice])] = [
        (.kind, "Kind", [("Folders", "folder"), ("Pictures", "picture"), ("Films", "film"), ("Sounds", "sound"), ("Documents", "document"), ("Code", "code"), ("Archives", "archive"), ("Programs", "program")]),
        (.changed, "Date", [("Today", "today"), ("Since yesterday", ">yesterday"), ("Last 7 days", "week"), ("Last 30 days", "month"), ("Last 12 months", "year"), ("Older than that", "<year")]),
        (.size, "Size", [("Over 1 MB", ">1mb"), ("Over 10 MB", ">10mb"), ("Over 100 MB", ">100mb"), ("Over 1 GB", ">1gb"), ("Under 1 MB", "<1mb")]),
        (.tag, "Tag", Tag.usual.map { ($0.name, $0.name.lowercased()) }),
    ]

    private enum Act { case names, inside, choose(Int) }
    private struct Chip { let title: String, rect: CGRect, isOn: Bool, act: Act }
    private var isInside: Bool { Query.isInside(text) }
    private func title(_ i: Int) -> (text: String, isOn: Bool) {
        let one = SearchBar.choices[i]
        guard let value = Query.value(one.key, in: text) else { return (one.name, false) }
        return (one.all.first { $0.value == value }?.title ?? value, true)
    }
    /// In a narrow window those that don't fit are left out; they can still be typed.
    private var chips: [Chip] {
        var x = RowLayout.inset + 4, all: [Chip] = []
        func add(_ title: String, _ isOn: Bool, _ act: Act, more: CGFloat = 0, gap: CGFloat = 8) {
            let width = look.lines.line(title, .init(font: .normal, role: .text)).width.rounded(.up) + 24 + more
            guard x + width <= bounds.width - RowLayout.inset else { x = .infinity; return }
            all.append(Chip(title: title, rect: CGRect(x: x, y: 8, width: width, height: 28), isOn: isOn, act: act))
            x += width + gap
        }
        add("Names", !isInside, .names, gap: 2)
        add("Inside texts", isInside, .inside, gap: 18)
        for i in SearchBar.choices.indices { let (text, isOn) = title(i); add(text, isOn, .choose(i), more: 14) }
        return all
    }

    override func makeZones() -> [Zone] {
        chips.map { chip in
            Zone(rect: chip.rect, name: chip.title, isOn: chip.isOn, action: { [weak self] in
                guard let self else { return }
                switch chip.act {
                case .names: if self.isInside { self.onChange(Query.turned(self.text, inside: false)) }
                case .inside: if !self.isInside { self.onChange(Query.turned(self.text, inside: true)) }
                case .choose(let i): self.popUp(self.menu(i), NSPoint(x: chip.rect.minX, y: chip.rect.maxY + 4), self)
                }
            })
        }
    }
    func menu(_ i: Int) -> NSMenu {
        let one = SearchBar.choices[i], now = Query.value(one.key, in: text)
        func line(_ title: String, _ value: String?) -> NSMenuItem {
            MenuLine(title, isOn: now == value) { [weak self] in self.map { $0.onChange(Query.with($0.text, one.key, value)) } }
        }
        return .make("", [line("Any " + one.name.lowercased(), nil), nil] + one.all.map { line($0.title, $0.value) })
    }

    override func paint(_ p: Painter) {
        p.fill(bounds, .panel)
        let radius = look.radius * 0.7, middle = bounds.midY
        for (i, chip) in chips.enumerated() {
            if chip.isOn { p.fill(chip.rect, .selection, radius: radius) } else if hovered == i { p.fill(chip.rect, .field, radius: radius) }
            p.text(chip.title, .normal, chip.isOn ? .on_selection : hovered == i ? .text : .muted, x: chip.rect.minX + 12, middle: middle)
            if case .choose = chip.act { p.symbol("chevron.down", chip.isOn ? .on_selection : .muted, at: CGPoint(x: chip.rect.maxX - 15, y: middle), size: 8, bold: true) }
        }
    }
}
