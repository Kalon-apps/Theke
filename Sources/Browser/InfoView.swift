import AppKit
import BrowserCore
import FileWorker

/// Everything about the chosen items in a calm box, with what can be changed: tags, the lock, who may do what.
/// What takes time, sizes of folders and checksums, is only worked out when somebody wants it.
@MainActor final class InfoView: ZonedView {
    struct Subject {
        var paths: [String]
        /// Those of them that have something in them.
        var folders: [String]
        var title: String
        /// Empty for several; then it is said how many of what there are.
        var kind: String
        var symbol: String
        var isPicture: Bool
        /// Shown as "Where".
        var place: String
    }
    let subject: Subject
    private(set) var info: FileInfo?
    private var pixels: String?
    enum Sum: Equatable { case unknown, working(Double), known(String), failed }
    private(set) var sum = Sum.unknown
    private var compared: (text: String, isGood: Bool)?
    enum Size: Equatable { case unknown, working(TreeSize), known(TreeSize) }
    private(set) var size = Size.unknown

    var onClose: () -> Void = {}
    var change: (Attributes) -> Void = { _ in }
    var editTags: () -> Void = {}
    var copy: (String) -> Void = { _ in }
    var clipboard: () -> String? = { nil }
    private let mayLook: @Sendable (String) -> Bool
    private var measuring: StopSign?, summing: StopSign?, reading: StopSign?
    /// The control that the keys are on.
    private(set) var focus: Int?
    /// How far it is scrolled, if the window is too small for all of it.
    private var top: CGFloat = 0

    init(_ look: Look, _ subject: Subject, mayLook: @escaping @Sendable (String) -> Bool) {
        (self.subject, self.mayLook) = (subject, mayLook)
        super.init(look)
        read()
    }
    required init?(coder: NSCoder) { nil }

    // MARK: Finding out

    /// Also after every change.
    func read() {
        reading?.raise()
        let stop = StopSign(), paths = subject.paths, isPicture = subject.isPicture && pixels == nil
        reading = stop
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            let info = FileInfo(paths, goOn: { !stop.isUp }), pixels = isPicture && info?.hasContent == true ? PreviewLoader.pixels(paths[0]) : nil
            DispatchQueue.main.async { [weak self] in
                Work.end()
                guard let self, !stop.isUp else { return }
                (self.info, self.pixels) = (info, pixels ?? self.pixels)
                rebuild()
            }
        }
    }
    /// Nothing goes on when the box is closed.
    func stop() { [reading, measuring, summing].forEach { $0?.raise() } }

    private func measure() {
        let stop = StopSign()
        measuring = stop
        size = .working(TreeSize())
        rebuild()
        FolderSizes.measure(subject.folders, mayLook: mayLook, stop) { [weak self] sums, soFar, isLast in
            let all = sums.values.reduce(soFar, +)
            self?.size = isLast ? .known(all) : .working(all)
            self?.rebuild()
        }
    }
    private func workOutSum() {
        let stop = StopSign(), path = subject.paths[0]
        summing = stop
        (sum, compared) = (.working(0), nil)
        rebuild()
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            var told = 0.0
            let found = Checksum.of(path, goOn: { !stop.isUp }) { part in
                guard part - told >= 0.01 else { return }
                told = part
                DispatchQueue.main.async { [weak self] in
                    guard let self, !stop.isUp, case .working = sum else { return }
                    sum = .working(part)
                    rebuild()
                }
            }
            DispatchQueue.main.async { [weak self] in
                Work.end()
                guard let self, !stop.isUp else { return }
                sum = found.map(Sum.known) ?? .failed
                rebuild()
            }
        }
    }
    private func compare(_ sum: String) {
        switch clipboard().flatMap({ Checksum.isNamed(sum, in: $0) }) {
        case true?: compared = ("Matches the clipboard", true)
        case false?: compared = ("Does not match the clipboard", false)
        case nil: compared = ("The clipboard has no SHA-256 checksum", false)
        }
        rebuild()
    }

    // MARK: What stands in it

    private enum Control { case button(String), flag(FileInfo.HowMany), box(FileInfo.HowMany) }
    private struct Line {
        var label = "", text = "", role = Palette.Role.text, tags: [Tag] = []
        var isMono = false, isHeading = false
        /// A little room above, before something else begins.
        var isNew = false
        var controls: [(control: Control, name: String, isEnabled: Bool, action: @MainActor () -> Void)] = []
    }

    private func lines() -> [Line] {
        guard let i = info else { return [] }
        guard i.count > 0 else { return [Line(label: "Location", text: "It no longer exists", role: .muted)] }
        let w = look.settings.wording, isOne = subject.paths.count == 1
        var all: [Line] = []
        if i.folders > 0 { all.append(folderSize(i, w)) } else if i.files > 0 { all.append(Line(label: "Size", text: w.size(i.bytes))) }
        if let pixels { all.append(Line(label: "Dimensions", text: pixels)) }
        if let goal = i.goal { all.append(Line(label: "Original", text: goal)) }
        all.append(Line(label: "Location", text: subject.place))
        if isOne {
            for (name, date) in [("Created", i.created), ("Modified", i.changed), ("Added", i.added), ("Opened", i.opened)] where date > 0 { all.append(Line(label: name, text: w.exactDate(date))) }
        }
        let mayChange = i.locked != .all
        let tags = i.tags.map(\.tag)
        all.append(Line(label: "Tags", text: tags.isEmpty ? "None" : "", role: .muted, tags: tags, isNew: true, controls: [(.button("Edit"), "Edit Tags", mayChange, { [weak self] in self?.editTags() })]))
        all.append(Line(label: "Locked", controls: [(.flag(i.locked), "Locked, \(word(i.locked))", true, { [weak self] in self?.change(.lock(i.locked != .all)) })]))
        if i.hasPermissions { all += permissions(i, mayChange) }
        if isOne, i.hasContent {
            var last = checksum()
            last[0].isNew = true
            all += last
        }
        return all
    }
    private var kind: String {
        guard subject.kind.isEmpty, let info else { return subject.kind }
        return [(info.files, "file"), (info.folders, "folder"), (info.links, "link")].filter { $0.0 > 0 }.map(Wording.count).joined(separator: ", ")
    }
    private func word(_ h: FileInfo.HowMany) -> String { switch h { case .none: "no"; case .some: "some"; case .all: "yes" } }

    private func folderSize(_ i: FileInfo, _ w: Wording) -> Line {
        switch size {
        case .unknown: return Line(label: "Size", controls: [(.button("Calculate"), "Calculate the size", true, { [weak self] in self?.measure() })])
        case .working(let s):
            return Line(label: "Size", text: "\(w.size(s.bytes + i.bytes)) so far", controls: [(.button("Stop"), "Stop calculating", true, { [weak self] in self?.measuring?.raise(); self?.size = .unknown; self?.rebuild() })])
        case .known(let s):
            return Line(label: "Size", text: w.size(s.bytes + i.bytes) + (subject.paths.count == 1 ? ", \(Wording.count(s.items, "item"))" : "") + (s.leftOut > 0 ? ", without \(Wording.count(s.leftOut, "inaccessible folder"))" : ""))
        }
    }

    private func permissions(_ i: FileInfo, _ mayChange: Bool) -> [Line] {
        let run = i.files == 0 ? "Open" : i.folders == 0 ? "Run" : "Run/Open"
        var all = [Line(label: "Permissions", isHeading: true, isNew: true, controls: ["Read", "Write", run].map { (.button($0), $0, false, {}) })]
        let mine = i.isMine ? "You" : i.owner ?? "Owners"
        for (who, shift) in [(mine, 6), ("Group" + (i.group.map { " “\($0)”" } ?? ""), 3), ("Everyone", 0)] as [(String, UInt16)] {
            all.append(Line(label: who, controls: zip([4, 2, 1] as [UInt16], ["read", "write", run.lowercased()]).map { bit, what in
                let bit = bit << shift, now = i.has(bit)
                return (.box(now), "\(who), \(what), \(word(now))", mayChange && i.isMine, { [weak self] in self?.change(now == .all ? .permissions(deny: bit) : .permissions(allow: bit)) })
            }))
        }
        return all
    }

    private func checksum() -> [Line] {
        let start: @MainActor () -> Void = { [weak self] in self?.workOutSum() }
        switch sum {
        case .unknown: return [Line(label: "SHA-256", controls: [(.button("Calculate"), "Calculate the SHA-256 checksum", true, start)])]
        case .failed: return [Line(label: "SHA-256", text: "It can't be read", role: .muted, controls: [(.button("Try Again"), "Try again", true, start)])]
        case .working(let part):
            return [Line(label: "SHA-256", text: "\(Int(part * 100)) %", controls: [(.button("Stop"), "Stop the checksum", true, { [weak self] in self?.summing?.raise(); self?.sum = .unknown; self?.rebuild() })])]
        case .known(let sum):
            return [Line(label: "SHA-256", text: sum, isMono: true, controls: [(.button("Copy"), "Copy the checksum", true, { [weak self] in self?.copy(sum) }),
                                                                             (.button("Compare"), "Compare with the clipboard", true, { [weak self] in self?.compare(sum) })])]
                + (compared.map { [Line(text: $0.text, role: $0.isGood ? .accent : .warning)] } ?? [])
        }
    }

    // MARK: Where it stands

    private var step: CGFloat { look.settings.fontSize + 14 }
    private let head: CGFloat = 76
    private let gap: CGFloat = 12
    private var shownLines: [Line] = []
    /// How far down each line begins, and all of them together.
    private var starts: [CGFloat] = [], tall: CGFloat = 0
    private var labels: CGFloat = 0
    /// The controls with their places, in the order of the keys.
    private var placed: [(control: Control, rect: CGRect, isEnabled: Bool, line: Int)] = []

    private var box: CGRect {
        let width = min(bounds.width - 32, 480), height = min(bounds.height - TopBar.height - 16, head + tall + 18)
        return CGRect(x: ((bounds.width - width) / 2).rounded(), y: max(TopBar.height + 4, ((bounds.height - height) * 0.45).rounded()), width: width, height: height)
    }
    private var inside: CGRect { CGRect(x: box.minX, y: box.minY + head, width: box.width, height: box.height - head - 8) }
    private func middle(_ line: Int) -> CGFloat { inside.minY + starts[line] + step / 2 - top }
    private func wide(_ text: String, _ font: TextFont) -> CGFloat { look.lines.line(text, .init(font: font, role: .text)).width }

    override func makeZones() -> [Zone] {
        shownLines = lines()
        (starts, tall) = ([], 0)
        for line in shownLines { if line.isNew { tall += gap }; starts.append(tall); tall += step }
        labels = min(170, shownLines.map { wide($0.label, .normal) }.max() ?? 0) + 20
        top = max(0, min(top, tall - inside.height))
        placed = []
        var zones: [Zone] = []
        for (n, line) in shownLines.enumerated() {
            let left = box.minX + 24 + labels
            var right = box.maxX - 24
            // Boxes stand below their headings, everything else at the right end.
            let isGrid = line.isHeading || line.controls.contains { if case .box = $0.control { true } else { false } }
            let column = min(84, (right - left) / 3)
            var rects: [CGRect] = []
            for (i, one) in line.controls.enumerated().reversed() {
                let width: CGFloat = switch one.control { case .button(let text): wide(text, .normal) + 24; case .flag: 38; case .box: 28 }
                rects.insert(isGrid ? CGRect(x: left + CGFloat(i) * column, y: middle(n) - 14, width: 28, height: 28) : CGRect(x: right - width, y: middle(n) - 12, width: width, height: 24), at: 0)
                right -= width + 8
            }
            guard !line.isHeading else { continue }
            for (one, rect) in zip(line.controls, rects) {
                placed.append((one.control, rect, one.isEnabled, n))
                // What is scrolled away can't be pressed.
                zones.append(Zone(rect: rect.minY >= inside.minY - 4 && rect.maxY <= inside.maxY + 4 ? rect : .zero, name: one.name, isEnabled: one.isEnabled, action: one.action))
            }
        }
        if let f = focus, f >= zones.count { focus = nil }
        return zones
    }
    override func pressedNothing(_ event: NSEvent) { if !box.contains(convert(event.locationInWindow, from: nil)) { onClose() } }
    override func scrollWheel(with event: NSEvent) {
        top -= event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : step)
        rebuild()
    }

    // MARK: Keys

    /// Everything can be reached and pressed with the keys alone.
    func press(_ chord: KeyChord) {
        guard chord.modifiers.isDisjoint(with: [.command, .control, .option]) else { return }
        switch chord.key {
        case "escape": onClose()
        case "tab": step(chord.modifiers.contains(.shift) ? -1 : 1)
        case "right", "l": step(1)
        case "left", "h": step(-1)
        case "down", "j": line(1)
        case "up", "k": line(-1)
        case "space", "return": if let focus, zones[focus].isEnabled { zones[focus].action() }
        default: break
        }
    }
    private func step(_ by: Int) {
        let able = placed.indices.filter { placed[$0].isEnabled }
        guard !able.isEmpty else { return }
        let now = focus.flatMap(able.firstIndex)
        move(to: able[now.map { ($0 + by + able.count) % able.count } ?? (by > 0 ? 0 : able.count - 1)])
    }
    /// To the nearest control in the next line that has one.
    private func line(_ by: Int) {
        guard let focus else { return step(by) }
        let here = placed[focus], others = placed.indices.filter { placed[$0].isEnabled && (placed[$0].line - here.line) * by > 0 }
        guard let next = others.map({ placed[$0].line }).min(by: { abs($0 - here.line) < abs($1 - here.line) }) else { return }
        move(to: others.filter { placed[$0].line == next }.min { abs(placed[$0].rect.midX - here.rect.midX) < abs(placed[$1].rect.midX - here.rect.midX) }!)
    }
    private func move(to new: Int) {
        focus = new
        let y = starts[placed[new].line]
        top = min(y, max(top, y + step - inside.height))
        rebuild()
    }

    // MARK: Drawing

    override func paint(_ p: Painter) {
        p.fill(bounds, .window, opacity: 0.6)
        p.fill(box, .panel, radius: look.radius * 1.2)
        p.frame(box, .line, radius: look.radius * 1.2)
        p.symbol(subject.symbol, subject.folders.count == subject.paths.count ? .folder : .file, at: CGPoint(x: box.minX + 42, y: box.minY + 38), size: 26)
        p.text(subject.title, .title, .text, x: box.minX + 74, middle: box.minY + 29, width: box.width - 98, cutMiddle: true)
        p.text(kind, .normal, .muted, x: box.minX + 74, middle: box.minY + 50, width: box.width - 98)
        p.context.saveGState()
        p.context.clip(to: inside)
        for (n, line) in shownLines.enumerated() where middle(n) + step > inside.minY && middle(n) - step < inside.maxY { paint(line, n, p) }
        for (i, one) in placed.enumerated() { paint(one.control, one.rect, isLit: hovered == i, isEnabled: one.isEnabled, isFocused: focus == i, p) }
        p.context.restoreGState()
    }
    private func paint(_ line: Line, _ n: Int, _ p: Painter) {
        let y = middle(n), left = box.minX + 24 + labels, first = placed.first { $0.line == n }?.rect.minX
        p.text(line.label, .normal, .muted, x: box.minX + 24, middle: y, width: labels - 12, cutMiddle: true)
        if line.isHeading {
            for (i, one) in line.controls.enumerated() { p.text(one.name, .small, .muted, x: left + CGFloat(i) * min(84, (box.maxX - 24 - left) / 3) + 6, middle: y) }
            return
        }
        let end = (first ?? box.maxX - 12) - 12
        var x = left
        for tag in line.tags where x + 30 < end {
            p.dot(tag.color, at: CGPoint(x: x + 5, y: y), size: 10)
            x += 16 + p.text(tag.name, .normal, .text, x: x + 16, middle: y, width: end - x - 16) + 14
        }
        p.text(line.text, line.isMono ? .mono : .normal, line.role, x: left, middle: y, width: end - left, cutMiddle: true)
    }
    private func paint(_ control: Control, _ r: CGRect, isLit: Bool, isEnabled: Bool, isFocused: Bool, _ p: Painter) {
        let small = look.radius * 0.7
        p.context.saveGState()
        if !isEnabled { p.context.setAlpha(0.45) }
        switch control {
        case .button(let text):
            p.fill(r, isLit ? .line : .field, radius: small)
            p.text(text, .normal, .text, x: r.minX + 12, middle: r.midY)
        case .flag(let now):
            let track = CGRect(x: r.minX, y: r.midY - 11, width: r.width, height: 22), round = min(11, look.radius * 1.1), isOn = now == .all
            p.fill(track, isOn ? .accent : .field, radius: round)
            if !isOn { p.frame(track, isLit ? .muted : .line, radius: round) }
            let x = switch now { case .none: track.minX + 3; case .some: track.midX - 8; case .all: track.maxX - 19 }
            p.fill(CGRect(x: x, y: track.minY + 3, width: 16, height: 16), isOn ? .on_accent : .muted, radius: min(8, look.radius * 0.8))
        case .box(let now):
            let mark = CGRect(x: r.minX + 6, y: r.midY - 8, width: 16, height: 16), isOn = now == .all
            p.fill(mark, isOn ? .accent : .field, radius: 4)
            if !isOn { p.frame(mark, isLit ? .muted : .line, radius: 4) }
            if now != .none { p.symbol(isOn ? "checkmark" : "minus", isOn ? .on_accent : .text, at: CGPoint(x: mark.midX, y: mark.midY), size: 9, bold: true) }
        }
        if isFocused { p.frame(r.insetBy(dx: -2, dy: -2), .accent, radius: small + 2, width: 1.5) }
        p.context.restoreGState()
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Info about \(subject.title)" }
    override func accessibilityValue() -> Any? { shownLines.filter { !$0.text.isEmpty || !$0.tags.isEmpty }.map { $0.label + " " + $0.text + $0.tags.map(\.name).joined(separator: ", ") }.joined(separator: ". ") }
}
