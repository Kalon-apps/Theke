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
        /// How much of a copy is done, from 0 to 1; -1 if that isn't known.
        var progress: Double?
        /// Nil if this can't be paused, else whether it is paused.
        var pause: Bool?
        /// Speed and time left; empty while they are not known.
        var pace = ""
        /// How many copies wait behind this one.
        var waiting = 0
        static func == (a: Content, b: Content) -> Bool {
            a.left == b.left && a.right == b.right && a.begun == b.begun && a.isWarning == b.isWarning && a.progress == b.progress && a.pause == b.pause && a.pace == b.pace && a.waiting == b.waiting && a.keys.map(\.title) == b.keys.map(\.title)
        }
    }
    var content = Content() { didSet { if content != oldValue { rebuild() } } }
    /// Set while the left side is a mistake in the settings; a click opens the file.
    var onWarning: (() -> Void)?
    var onStop: () -> Void = {}
    var onPause: () -> Void = {}
    var onWaiting: () -> Void = {}
    private var stop: CGRect { CGRect(x: bounds.width - 46, y: 3, width: 28, height: bounds.height - 10) }
    private var pause: CGRect? { content.pause == nil ? nil : stop.offsetBy(dx: -30, dy: 0) }
    private var waitingText: String { "\(content.waiting) waiting" }
    private var waiting: CGRect? {
        guard content.waiting > 0, let pause else { return nil }
        let width = look.lines.line(waitingText, .init(font: .normal, role: .text)).width + 16
        return CGRect(x: pause.minX - width - 4, y: stop.minY, width: width, height: stop.height)
    }

    /// Whether a sentence can be read to its end here.
    func fits(_ text: String) -> Bool {
        let right = content.right.isEmpty ? 0 : look.lines.line(content.right, .init(font: .normal, role: .muted)).width + 20
        return look.lines.line(text, .init(font: .normal, role: .muted)).width <= bounds.width - 40 - right
    }

    override func makeZones() -> [Zone] {
        if content.progress != nil {
            var zones = [Zone(rect: stop, name: "Stop", action: { [weak self] in self?.onStop() })]
            if let pause { zones.append(Zone(rect: pause, name: content.pause == true ? "Go on" : "Pause", tip: content.pause == true ? "Go on" : "Pause", action: { [weak self] in self?.onPause() })) }
            if let waiting { zones.append(Zone(rect: waiting, name: waitingText, tip: "Show what waits", action: { [weak self] in self?.onWaiting() })) }
            return zones
        }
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
        if let part = content.progress {
            if hovered == 0 { p.fill(stop, .field, radius: 5) }
            p.symbol("xmark", .muted, at: CGPoint(x: stop.midX, y: middle), size: 9, bold: true)
            if let pause {
                if hovered == 1 { p.fill(pause, .field, radius: 5) }
                p.symbol(content.pause == true ? "play.fill" : "pause.fill", content.pause == true ? .accent : .muted, at: CGPoint(x: pause.midX, y: middle), size: 9)
            }
            if let waiting {
                if hovered == 2 { p.fill(waiting, .field, radius: 5) }
                p.text(waitingText, .normal, .text, x: waiting.minX + 8, middle: middle)
            }
            var end = (waiting ?? pause ?? stop).minX - 8
            if part >= 0 {
                let bar = CGRect(x: end - 140, y: middle - 2, width: 140, height: 4)
                p.fill(bar, .line, radius: 2)
                p.fill(CGRect(x: bar.minX, y: bar.minY, width: max(4, bar.width * part), height: 4), .accent, radius: 2)
                end = bar.minX - 12
                end -= p.text("\(Int(part * 100)) %", .normal, .muted, x: end, middle: middle, fromRight: true) + 16
            }
            // In a narrow window the name of what is done counts for more.
            if !content.pace.isEmpty, end - left - look.lines.line(content.pace, .init(font: .normal, role: .muted)).width > 200 {
                end -= p.text(content.pace, .normal, .muted, x: end, middle: middle, fromRight: true) + 16
            }
            p.text(content.left, .normal, .muted, x: left, middle: middle, width: end - left, cutMiddle: true)
            return
        }
        let used = content.right.isEmpty ? 0 : p.text(content.right, .normal, .muted, x: right, middle: middle, fromRight: true) + 20
        p.text(content.left, .normal, content.isWarning ? .warning : .muted, x: left, middle: middle, width: right - left - used)
    }
    override func isAccessibilityElement() -> Bool { !content.left.isEmpty }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityValue() -> Any? { content.left + (content.right.isEmpty ? "" : ", " + content.right) }
}
