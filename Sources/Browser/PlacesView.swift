import AppKit
import BrowserCore

/// The folders visited lately, the pinned ones and the disks, found by typing a part of their path.
@MainActor final class PlacesView: ChoiceView {
    /// Without a path it is the line that forgets the recent ones.
    struct Line { let path: String?, title: String, detail: String, symbol: String }
    private let lines: [Line]
    private(set) var shown: [Line] = []
    /// The line, and whether it is wanted in a new tab; nil if none was taken.
    var onDone: (Line?, Bool) -> Void = { _, _ in }

    init(_ look: Look, lines: [Line]) {
        self.lines = lines
        super.init(look, hint: "Where do you want to go?")
        narrow("")
    }
    required init?(coder: NSCoder) { nil }

    override func find(_ text: String) {
        let words = NameTest(words: text)
        shown = lines.filter { words.accepts($0.title + " " + ($0.path ?? "")) }
    }
    override var number: Int { shown.count }
    override var nothing: String { lines.isEmpty ? "You have not been anywhere else yet" : "No place is called that" }
    override func name(of i: Int) -> String { [shown[i].title, shown[i].detail].filter { !$0.isEmpty }.joined(separator: ", ") }
    override func take(_ i: Int?) { onDone(i.map { shown[$0] }, false) }
    override func takes(_ command: Command) -> Bool {
        guard command == .open_in_tab, chosen < shown.count, shown[chosen].path != nil else { return false }
        onDone(shown[chosen], true)
        return true
    }
    override func paintLine(_ i: Int, in r: CGRect, isChosen: Bool, _ p: Painter) {
        let line = shown[i]
        p.symbol(line.symbol, isChosen ? .on_selection : .muted, at: CGPoint(x: r.minX + 18, y: r.midY), size: 12)
        let detail = line.detail.isEmpty ? 0 : p.text(line.detail, .small, isChosen ? .on_selection : .muted, x: r.maxX - 14, middle: r.midY, width: r.width * 0.45, cutMiddle: true, fromRight: true)
        p.text(line.title, .normal, line.path == nil && !isChosen ? .muted : isChosen ? .on_selection : .text, x: r.minX + 36, middle: r.midY, width: r.width - 62 - detail, cutMiddle: true)
    }
    override func accessibilityLabel() -> String? { "Recent places" }
}
