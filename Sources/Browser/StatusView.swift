import AppKit
import BrowserCore

/// The line at the bottom: what is here and selected, what keys can follow, or what went wrong.
@MainActor final class StatusView: ZonedView {
    static let height: CGFloat = 32
    struct Content: Equatable {
        var left = ""
        var right = ""
        /// Keys that can follow the ones pressed: ("h", "Home").
        var keys: [(key: String, title: String)] = []
        var begun = ""
        var isWarning = false
        static func == (a: Content, b: Content) -> Bool {
            a.left == b.left && a.right == b.right && a.begun == b.begun && a.isWarning == b.isWarning && a.keys.map(\.title) == b.keys.map(\.title)
        }
    }
    var content = Content() { didSet { if content != oldValue { rebuild() } } }
    /// Set while the left side is a mistake in the settings; a click opens the file.
    var onWarning: (() -> Void)?

    override func makeZones() -> [Zone] {
        guard content.isWarning, let onWarning else { return [] }
        return [Zone(rect: bounds.insetBy(dx: 8, dy: 2), name: content.left, tip: "Open the settings file", action: onWarning)]
    }

    override func paint(_ p: Painter) {
        let middle = bounds.midY - 2, left: CGFloat = 20, right = bounds.width - 20
        if !content.begun.isEmpty {
            var x = left + p.text(content.begun, .strong, .accent, x: left, middle: middle) + 16
            for (key, title) in content.keys {
                let k = look.lines.line(key, .init(font: .strong, role: .text)).width, t = look.lines.line(title, .init(font: .normal, role: .muted)).width
                guard x + k + 6 + t < right else { p.text("…", .normal, .muted, x: x, middle: middle); break }
                p.text(key, .strong, .text, x: x, middle: middle)
                p.text(title, .normal, .muted, x: x + k + 6, middle: middle)
                x += k + t + 22
            }
            return
        }
        let used = content.right.isEmpty ? 0 : p.text(content.right, .normal, .muted, x: right, middle: middle, fromRight: true) + 20
        p.text(content.left, .normal, content.isWarning ? .warning : .muted, x: left, middle: middle, width: right - left - used)
    }
    override func isAccessibilityElement() -> Bool { !content.left.isEmpty }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityValue() -> Any? { content.left + (content.right.isEmpty ? "" : ", " + content.right) }
}
