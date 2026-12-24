import AppKit
import BrowserCore

/// What the preview shows: a picture or the beginning of a text, the name, and some facts.
struct Preview {
    var name = ""
    var symbol = ""
    var symbolRole = Palette.Role.file
    var picture: CGImage?
    var text: [String]?
    /// Markdown headings are lit.
    var isMarkdown = false
    var facts: [(String, String)] = []
    /// Why there is no picture, in one sentence.
    var note: String?
}

@MainActor final class PreviewView: NSView {
    var look: Look { didSet { needsDisplay = true } }
    var preview: Preview? { didSet { needsDisplay = true } }
    var onResize: (Double) -> Void = { _ in }

    init(_ look: Look) {
        self.look = look
        super.init(frame: .zero)
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        needsDisplay = true
    }

    override func draw(_ dirty: NSRect) {
        guard let p = Painter(look) else { return }
        p.fill(CGRect(x: isLeft ? bounds.width - 1 : 0, y: 0, width: 1, height: bounds.height), .line)
        guard let preview else { return }
        let box = CGRect(x: 20, y: 24, width: bounds.width - 40, height: bounds.height - 40)
        let lineHeight = look.settings.fontSize + 11
        let factsHeight = CGFloat(preview.facts.count) * lineHeight + 58 + (preview.note == nil ? 0 : lineHeight)
        var y = box.minY
        let room = max(60, box.height - factsHeight)
        if let text = preview.text {
            y = draw(text, preview.isMarkdown, CGRect(x: box.minX, y: y, width: box.width, height: min(room, max(180, bounds.height * 0.55))), p)
        } else if let picture = preview.picture {
            let size = CGSize(width: picture.width, height: picture.height)
            let scale = min(box.width / size.width, min(room, box.width * 1.35) / size.height)
            // A small icon is not blown up until it is blurred.
            let shown = CGSize(width: (size.width * min(scale, 1)).rounded(), height: (size.height * min(scale, 1)).rounded())
            let rect = CGRect(x: (box.midX - shown.width / 2).rounded(), y: y, width: shown.width, height: shown.height)
            p.context.saveGState()
            p.context.interpolationQuality = .high
            p.context.addPath(Painter.rounded(rect, look.radius * 0.6))
            p.context.clip()
            p.image(picture, rect)
            p.context.restoreGState()
            y = rect.maxY
        } else {
            let height = min(room, 130)
            p.fill(CGRect(x: box.minX, y: y, width: box.width, height: height), .field, radius: look.radius, opacity: 0.6)
            p.symbol(preview.symbol, preview.symbolRole, at: CGPoint(x: box.midX, y: y + height / 2), size: 40)
            y += height
        }
        y += 28
        y = drawName(preview.name, box, y, p) + 26
        if let note = preview.note { p.text(note, .normal, .muted, x: box.minX, middle: y, width: box.width); y += lineHeight }
        let widest = preview.facts.map { look.lines.line($0.0, .init(font: .normal, role: .muted)).width }.max() ?? 0
        let label = min(CGFloat(6.5 * look.settings.fontSize), widest + 16)
        for (name, value) in preview.facts where y < bounds.height - 8 {
            p.text(name, .normal, .muted, x: box.minX, middle: y)
            p.text(value, .normal, .text, x: box.minX + label, middle: y, width: box.width - label, cutMiddle: true)
            y += lineHeight
        }
    }

    /// The whole name on up to three lines; a longer one is cut in the middle of the last line.
    private func drawName(_ name: String, _ box: CGRect, _ y: CGFloat, _ p: Painter) -> CGFloat {
        let style = TextLines.Style(font: .title, role: .text)
        let all = look.lines.string(name, style), length = CFAttributedStringGetLength(all)
        let setter = CTTypesetterCreateWithAttributedString(all)
        var start = 0, y = y, lines = 0
        while start < length {
            let count = lines == 2 ? length - start : CTTypesetterSuggestLineBreak(setter, start, Double(box.width))
            let part = (name as NSString).length == length ? (name as NSString).substring(with: NSRange(location: start, length: count)) : name
            p.text(part, .title, .text, x: box.minX, middle: y, width: box.width, cutMiddle: true)
            start += count
            lines += 1
            if start < length { y += look.settings.fontSize + 8 }
        }
        return y
    }

    /// The first lines in a quiet box. Returns where it ends.
    private func draw(_ text: [String], _ isMarkdown: Bool, _ box: CGRect, _ p: Painter) -> CGFloat {
        let step = (look.lines.font(.mono).pointSize * 1.55).rounded(), inner = box.insetBy(dx: 14, dy: 14)
        let height = min(box.height, max(80, CGFloat(text.count) * step + 28))
        let frame = CGRect(x: box.minX, y: box.minY, width: box.width, height: height)
        p.fill(frame, .field, radius: look.radius, opacity: 0.7)
        let fits = Int((height - 28) / step)
        for (i, line) in text.prefix(fits).enumerated() where !line.isEmpty {
            p.text(line, .mono, isMarkdown && line.hasPrefix("#") ? .accent : .text, x: inner.minX, middle: inner.minY + (CGFloat(i) + 0.5) * step, width: inner.width)
        }
        return frame.maxY
    }

    // MARK: Width

    private var isLeft: Bool { look.settings.previewSide == .left }
    /// At the side of the files.
    var grip: CGRect { CGRect(x: isLeft ? bounds.width - 6 : 0, y: 0, width: 6, height: bounds.height) }
    /// If its edge were dragged to here.
    func width(at x: CGFloat) -> Double { Double(min(800, max(200, isLeft ? x : bounds.width - x))) }
    override func resetCursorRects() { addCursorRect(grip, cursor: .resizeLeftRight) }
    private var isDragging = false
    override func mouseDown(with event: NSEvent) { isDragging = grip.contains(convert(event.locationInWindow, from: nil)) }
    override func mouseDragged(with event: NSEvent) {
        guard isDragging else { return }
        onResize(width(at: convert(event.locationInWindow, from: nil).x))
    }
    override func mouseUp(with event: NSEvent) { isDragging = false }
    override var mouseDownCanMoveWindow: Bool { false }

    override func isAccessibilityElement() -> Bool { preview != nil }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { "Preview" }
    override func accessibilityValue() -> Any? { preview.map { ([$0.name, $0.note ?? ""] + $0.facts.map { $0.0 + " " + $0.1 }).filter { !$0.isEmpty }.joined(separator: ", ") } }
}
