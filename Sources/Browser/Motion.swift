import AppKit
import BrowserCore

/// The only movement of the program's own: what comes over the window by itself or by a key grows out of nothing for a moment.
/// It is there and takes keys from the first instant, only the picture follows. What the person moves, such as files and folders, is never delayed.
@MainActor enum Motion {
    static let length = 0.12
    static func appear(_ view: NSView, _ look: Look, isSeen: Bool) {
        guard isSeen, isWanted(look) else { return }
        // Without this the layer is made only when the view is drawn.
        view.wantsLayer = true
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue, fade.duration, fade.timingFunction) = (0, 1, length, CAMediaTimingFunction(name: .easeOut))
        view.layer?.add(fade, forKey: "appear")
    }
    /// The same for a menu, which is a window of its own.
    static func appear(_ window: NSWindow, _ look: Look) {
        guard isWanted(look) else { return }
        window.alphaValue = 0
        NSAnimationContext.runAnimationGroup {
            $0.duration = length
            window.animator().alphaValue = 1
        }
    }
    private static func isWanted(_ look: Look) -> Bool { look.settings.motion && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}
extension BrowserController {
    /// Over everything else in the window.
    func putOver(_ view: NSView) {
        root.addSubview(view)
        Motion.appear(view, look, isSeen: app.outside.showsWindows)
    }
}
