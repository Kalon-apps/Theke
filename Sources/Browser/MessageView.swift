import AppKit
import BrowserCore

/// Stands in for the rows when there are none: an empty folder, no finds, or a folder that can't be read.
@MainActor final class MessageView: ZonedView {
    struct Content: Equatable {
        var symbol: String
        var title: String
        var text = ""
        var button: String?
    }
    var content: Content? {
        didSet {
            guard content != oldValue else { return }
            isHidden = content == nil
            rebuild()
        }
    }
    var onButton: () -> Void = {}

    private var button: CGRect? {
        guard let title = content?.button else { return nil }
        let width = look.lines.line(title, .init(font: .strong, role: .text)).width + 32
        return CGRect(x: (bounds.midX - width / 2).rounded(), y: bounds.height * 0.42 + 78, width: width, height: 32)
    }
    override func makeZones() -> [Zone] { button.map { [Zone(rect: $0, name: content!.button!, action: { [weak self] in self?.onButton() })] } ?? [] }

    override func paint(_ p: Painter) {
        p.fill(bounds, .panel)
        guard let content else { return }
        let y = (bounds.height * 0.42).rounded()
        p.symbol(content.symbol, .line, at: CGPoint(x: bounds.midX, y: y - 48), size: 44)
        center(content.title, .title, .text, y, p)
        var at = y + 26
        for line in content.text.split(separator: "\n") { center(String(line), .normal, .muted, at, p); at += look.settings.fontSize + 6 }
        if let button {
            p.fill(button, hovered == nil ? .field : .line, radius: look.radius * 0.7)
            center(content.button!, .strong, .text, button.midY, p)
        }
    }
    private func center(_ text: String, _ font: TextFont, _ role: Palette.Role, _ y: CGFloat, _ p: Painter) {
        let room = bounds.width - 40, width = min(room, look.lines.line(text, .init(font: font, role: role)).width)
        p.text(text, font, role, x: (bounds.midX - width / 2).rounded(), middle: y, width: room + 1)
    }
    override func mouseDown(with event: NSEvent) { super.mouseDown(with: event) }
    override func isAccessibilityElement() -> Bool { content != nil }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityValue() -> Any? { content.map { $0.title + ". " + $0.text } }
}
