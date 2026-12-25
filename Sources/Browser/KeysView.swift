import AppKit
import BrowserCore

/// All keys on one page, over the window. Any key or click puts it away.
@MainActor final class KeysView: NSView {
    private let look: Look
    private let page: Page
    private let scroll = NSScrollView()
    var onClose: () -> Void = {}

    init(_ look: Look, _ map: KeyMap, _ own: [OwnCommand] = []) {
        self.look = look
        let mine = own.compactMap { c in c.key.map { (title: c.name, keys: [$0.spelled], isOff: false) } }
        page = Page(look, KeysView.groups(map, look.settings.fileChanges) + (mine.isEmpty ? [] : [("Custom Commands", mine)]))
        super.init(frame: .zero)
        scroll.documentView = page
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false
        addSubview(scroll)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    typealias Group = (title: String, rows: [(title: String, keys: [String], isOff: Bool)])

    static func groups(_ map: KeyMap, _ changes: Bool = true) -> [Group] {
        Command.Group.allCases.map { group in
            var rows: [(title: String, keys: [String], isOff: Bool)] = []
            for command in Command.all where command.info.group == group {
                let keys = map.keys(for: command).map(\.spelled)
                // Eight lines that say the same would only fill the page.
                if command == .tab_1, map.keys(for: .tab_1) == [KeySequence(keys: "cmd+1")!], map.keys(for: .tab_8) == [KeySequence(keys: "cmd+8")!] { rows.append(("Go to Tab 1 to 8", ["Cmd + 1 to 8"], false)); continue }
                if rows.contains(where: { $0.title == "Go to Tab 1 to 8" }), command.rawValue.hasPrefix("tab_") { continue }
                if !keys.isEmpty { rows.append((command.title, keys, command.changesFiles && !changes)) }
            }
            return (group.rawValue + (rows.contains { $0.isOff } ? " (turned off)" : ""), rows)
        }.filter { !$0.rows.isEmpty }
    }

    private var box: CGRect {
        // Below the window's own buttons, which are always in front.
        let above = TopBar.height, room = bounds.height - above - 24
        let width = min(bounds.width - 40, page.widest), height = min(room, page.height(for: width) + 24)
        return CGRect(x: ((bounds.width - width) / 2).rounded(), y: (above + (room - height) / 2).rounded(), width: width, height: height)
    }
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        let box = box
        scroll.frame = box.insetBy(dx: 0, dy: 12)
        page.setFrameSize(NSSize(width: box.width, height: page.height(for: box.width)))
        needsDisplay = true
    }
    override func draw(_ dirty: NSRect) {
        guard let p = Painter(look) else { return }
        p.fill(bounds, .window, opacity: 0.75)
        p.fill(box, .panel, radius: look.radius * 1.2)
        p.frame(box, .line, radius: look.radius * 1.2)
    }
    override func mouseDown(with event: NSEvent) { onClose() }
    override func rightMouseDown(with event: NSEvent) { onClose() }

    /// Where not all fits, the bar at the side shows for a moment that there is more.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if page.frame.height > scroll.frame.height { scroll.flashScrollers() }
    }
    func scrollBy(_ pages: CGFloat) {
        let clip = scroll.contentView
        let y = max(0, min(clip.bounds.minY + clip.bounds.height * pages, page.frame.height - clip.bounds.height))
        clip.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(clip)
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityValue() -> Any? { page.groups.map { $0.title + ": " + $0.rows.map { $0.title + " " + $0.keys.joined(separator: " or ") }.joined(separator: ", ") }.joined(separator: ". ") }

    /// The groups in up to four columns, each group whole.
    @MainActor private final class Page: NSView {
        let look: Look
        let groups: [Group]
        private var step: CGFloat { look.settings.fontSize + 5 }
        init(_ look: Look, _ groups: [Group]) {
            self.look = look
            self.groups = groups
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        override var isFlipped: Bool { true }

        private func wide(_ text: String) -> CGFloat { look.lines.line(text, .init(font: .small, role: .text)).width.rounded(.up) }
        /// Room for each name with its first key.
        private lazy var columnWidth: CGFloat = (groups.flatMap(\.rows).map { wide($0.title) + wide($0.keys[0]) }.max() ?? 0) + 28 + 22
        /// Four columns at the most, and not wider than they need to be.
        var widest: CGFloat { 20 + 4 * columnWidth }
        private func height(_ g: Group) -> CGFloat { CGFloat(g.rows.count) * step + 42 }
        /// Fills each column up to an equal share before the next begins.
        private func columns(_ width: CGFloat) -> [[Group]] {
            let count = max(1, min(4, Int((width - 20) / columnWidth)))
            var best: [[Group]] = [], limit = groups.map(height).max() ?? 0
            while true {
                best = [[]]
                var used: CGFloat = 0
                for g in groups {
                    if used + height(g) > limit, !best[best.count - 1].isEmpty { best.append([]); used = 0 }
                    best[best.count - 1].append(g)
                    used += height(g)
                }
                if best.count <= count { return best }
                limit += step
            }
        }
        func height(for width: CGFloat) -> CGFloat { (columns(width).map { $0.reduce(0) { $0 + height($1) } }.max() ?? 0) + 12 }

        override func draw(_ dirty: NSRect) {
            guard let p = Painter(look) else { return }
            let columns = columns(bounds.width), width = (bounds.width - 20) / CGFloat(columns.count)
            for (i, column) in columns.enumerated() {
                let x = 10 + CGFloat(i) * width + 14, right = x + width - 28
                var y: CGFloat = 22
                for group in column {
                    p.text(group.title, .strong, .accent, x: x, middle: y)
                    y += step + 4
                    for row in group.rows {
                        let title = p.text(row.title, .small, .muted, x: x, middle: y, width: right - x - 24)
                        var at = right
                        // As many of its keys as there is room for, the first ones first. The settings show them all.
                        let widths = row.keys.map(wide), between = wide("or") + 14
                        var count = row.keys.count
                        while count > 1, widths[..<count].reduce(0, +) + CGFloat(count - 1) * between > right - x - title - 12 { count -= 1 }
                        for k in (0..<count).reversed() {
                            at -= p.text(row.keys[k], .small, row.isOff ? .muted : .text, x: at, middle: y, fromRight: true) + 7
                            if k > 0 { at -= p.text("or", .small, .muted, x: at, middle: y, fromRight: true) + 7 }
                        }
                        y += step
                    }
                    y += 38 - step
                }
            }
        }
    }
}
