import AppKit
import BrowserCore

/// Stands above the files while they are in an archive, and takes them out.
@MainActor final class ArchiveBar: ZonedView {
    static let height: CGFloat = 44
    struct Content: Equatable {
        var name = ""
        var selected = 0
        /// The key that takes the selected ones out.
        var key = ""
    }
    var content = Content() { didSet { if content != oldValue { rebuild() } } }
    /// Gets whether all is wanted.
    var onExtract: (Bool) -> Void = { _ in }

    private struct Button { let title: String, key: String, rect: CGRect, isAll: Bool }
    /// From the right. In a narrow window the first one is enough.
    private var buttons: [Button] {
        var right = bounds.width - RowLayout.inset - 4, all: [Button] = []
        for isAll in [true, false] where isAll || content.selected > 0 {
            let title = isAll ? "Extract All" : "Extract " + Wording.count(content.selected, "item"), key = isAll == (content.selected == 0) ? content.key : ""
            let width = textWidth(title, .strong) + (key.isEmpty ? 0 : textWidth(key, .small) + 8) + 24
            guard isAll || right - width > 160 else { break }
            all.append(Button(title: title, key: key, rect: CGRect(x: right - width, y: 8, width: width, height: 28), isAll: isAll))
            right -= width + 8
        }
        return all
    }
    private func textWidth(_ text: String, _ font: TextFont) -> CGFloat { look.lines.line(text, .init(font: font, role: .text)).width }

    override func makeZones() -> [Zone] { buttons.map { button in Zone(rect: button.rect, name: button.title, action: { [weak self] in self?.onExtract(button.isAll) }) } }

    override func paint(_ p: Painter) {
        p.fill(bounds, .panel)
        let x = RowLayout.inset + 10, middle = bounds.midY, buttons = buttons
        p.symbol("doc.zipper", .accent, at: CGPoint(x: x + 7, y: middle), size: 13)
        let room = (buttons.last?.rect.minX ?? bounds.width) - x - 38, whole = "Archive “\(content.name)”"
        p.text(textWidth(whole, .normal) <= room ? whole : content.name, .normal, .muted, x: x + 26, middle: middle, width: room, cutMiddle: true)
        for (i, button) in buttons.enumerated() {
            p.fill(button.rect, hovered == i ? .line : .field, radius: look.radius * 0.7)
            let used = p.text(button.title, .strong, .text, x: button.rect.minX + 12, middle: middle)
            if !button.key.isEmpty { p.text(button.key, .small, .muted, x: button.rect.minX + 12 + used + 8, middle: middle) }
        }
    }
}
