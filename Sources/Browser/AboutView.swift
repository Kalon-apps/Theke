import AppKit
import BrowserCore

/// What the program is, over the window. Any key or a click beside it puts it away.
@MainActor final class AboutView: ZonedView {
    static var icon = NSImage(named: NSImage.applicationIconName)
    private let outside: Outside
    var onClose: () -> Void = {}

    init(_ look: Look, _ outside: Outside) {
        self.outside = outside
        super.init(look)
    }
    required init?(coder: NSCoder) { nil }

    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "for trying out"
    private let lines: [(text: String, font: TextFont, role: Palette.Role, step: CGFloat)] = [
        (Product.name, .strong, .text, 22),
        ("Θήκη, Greek for a case, box or chest to put things in", .normal, .text, 30),
        ("A small, quick file manager for macOS", .normal, .muted, 20),
        ("Version \(version)", .normal, .muted, 30),
        ("MIT licence. After the ideas of Luciole; parts from Thyra", .small, .muted, 0),
    ]
    private let links = [("Project on GitHub", Product.home), ("Licence", "LICENSE"), ("Credits", "NOTICE")]

    private var textHeight: CGFloat { 46 + lines.reduce(0) { $0 + $1.step } + 74 }
    /// It takes the room that the text leaves; in the smallest window that is none.
    private var picture: CGFloat {
        let room = min(128, bounds.height - TopBar.height - 12 - textHeight)
        return room < 40 ? 0 : room.rounded()
    }
    private var box: CGRect {
        let width = min(bounds.width - 32, 440), height = textHeight + picture
        return CGRect(x: ((bounds.width - width) / 2).rounded(), y: max(TopBar.height + 4, ((bounds.height - height) * 0.45).rounded()), width: width, height: height)
    }
    override func makeZones() -> [Zone] {
        let widths = links.map { look.lines.line($0.0, .init(font: .normal, role: .text)).width + 28 }
        var x = box.midX - (widths.reduce(0, +) + 16) / 2
        return zip(links, widths).map { link, width in
            defer { x += width + 8 }
            return Zone(rect: CGRect(x: x.rounded(), y: box.maxY - 48, width: width, height: 30), name: link.0, action: { [weak self] in self?.open(link.1) })
        }
    }
    private func open(_ place: String) {
        guard let url = place.hasPrefix("https:") ? URL(string: place) : Bundle.main.url(forResource: place, withExtension: nil) else { return }
        outside.open(url, with: nil) { _, _ in }
    }
    override func pressedNothing(_ event: NSEvent) { if !box.contains(convert(event.locationInWindow, from: nil)) { onClose() } }

    override func paint(_ p: Painter) {
        p.fill(bounds, .window, opacity: 0.6)
        p.fill(box, .panel, radius: look.radius * 1.2)
        p.frame(box, .line, radius: look.radius * 1.2)
        let place = CGRect(x: (box.midX - picture / 2).rounded(), y: box.minY + 22, width: picture, height: picture)
        AboutView.icon?.draw(in: place, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        var y = place.maxY + 24
        for line in lines {
            let width = min(box.width - 32, look.lines.line(line.text, .init(font: line.font, role: line.role)).width)
            p.text(line.text, line.font, line.role, x: (box.midX - width / 2).rounded(), middle: y, width: box.width - 32)
            y += line.step
        }
        for (i, zone) in zones.enumerated() {
            p.fill(zone.rect, hovered == i ? .line : .field, radius: look.radius * 0.7)
            p.text(zone.name, .normal, .text, x: zone.rect.minX + 14, middle: zone.rect.midY)
        }
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "About \(Product.name)" }
    override func accessibilityValue() -> Any? { lines.map(\.text).joined(separator: ". ") }
}
