import AppKit
import BrowserCore
import QuickLookUI

/// A window whose title bar is our own top row. It gives every key to its controller first.
@MainActor final class BrowserWindow: NSWindow {
    weak var controller: BrowserController?

    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                   backing: .buffered, defer: true)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        // macOS would take twice the memory for each picture of the window, for shades that nothing here has.
        depthLimit = .twentyfourBitRGB
        minSize = NSSize(width: 460, height: 320)
        tabbingMode = .disallowed
        collectionBehavior = .fullScreenPrimary
    }

    /// Keys with Cmd or Ctrl come here before the menus see them.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if !event.modifierFlags.isDisjoint(with: [.command, .control]), controller?.handle(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
    override func noResponder(for selector: Selector) { if selector == #selector(keyDown(with:)) { controller?.app.outside.alert() } }
    /// These of the menu, when no text field takes them.
    @objc func undo(_ sender: Any?) { textUndo.map { $0.undo() } ?? controller?.run(.undo) }
    @objc func redo(_ sender: Any?) { textUndo.map { $0.redo() } ?? controller?.run(.redo) }
    private var textUndo: UndoManager? { (firstResponder as? NSTextView)?.undoManager }
    @objc func cut(_ sender: Any?) { controller?.run(.cut_files) }
    @objc func paste(_ sender: Any?) { controller?.run(.paste) }
    @objc func copy(_ sender: Any?) { controller?.run(.copy_files) }
    @objc override func selectAll(_ sender: Any?) { controller?.run(.select_all) }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, controller?.handle(event) == true { return }
        if controller?.app.opensMenu(event, in: self) == true { return }
        if event.type == .otherMouseDown, event.buttonNumber == 3 { controller?.run(.back); return }
        if event.type == .otherMouseDown, event.buttonNumber == 4 { controller?.run(.forward); return }
        super.sendEvent(event)
    }

    /// Screen readers follow the entry of an open menu, although the keys stay with the window.
    override var accessibilityFocusedUIElement: Any? { controller?.app.popUpMenu?.focus ?? super.accessibilityFocusedUIElement }

    /// The window's own three buttons stand in the middle of our top row, which is higher than a title bar.
    func placeButtons() {
        let buttons = [ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap(standardWindowButton)
        guard let bar = buttons.first?.superview?.superview, !styleMask.contains(.fullScreen), let frameView = bar.superview else { return }
        bar.frame = NSRect(x: 0, y: frameView.frame.height - TopBar.height, width: frameView.frame.width, height: TopBar.height)
        for (i, button) in buttons.enumerated() {
            button.setFrameOrigin(NSPoint(x: 18 + CGFloat(i) * 21, y: ((TopBar.height - button.frame.height) / 2).rounded()))
        }
    }

    override nonisolated func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override nonisolated func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { MainActor.assumeIsolated { controller?.quickLook.begin(panel) } }
    override nonisolated func endPreviewPanelControl(_ panel: QLPreviewPanel!) { MainActor.assumeIsolated { controller?.quickLook.end(panel) } }
}

/// A plain coloured area. It costs no memory for a picture, because its layer only has a colour.
@MainActor final class PlainView: NSView {
    var color: CGColor { didSet { needsDisplay = true } }
    var radius: CGFloat { didSet { needsDisplay = true } }
    init(_ color: CGColor, radius: CGFloat = 0) {
        self.color = color
        self.radius = radius
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = color
        layer?.cornerRadius = radius
    }
    var onLayout: () -> Void = {}
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        onLayout()
    }
}

/// What is behind the window, blurred, with a colour over it. macOS makes it solid where the person wants less transparency.
@MainActor final class GlassView: NSVisualEffectView {
    let tint = PlainView(.clear)
    init() {
        super.init(frame: .zero)
        material = .underWindowBackground
        blendingMode = .behindWindow
        state = .active
        addSubview(tint)
    }
    required init?(coder: NSCoder) { nil }
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        tint.frame = bounds
    }
}

/// A narrow strip between two parts of the window that can be dragged.
@MainActor final class GripView: NSView {
    var onDrag: (CGFloat) -> Void = { _ in }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) { onDrag(event.locationInWindow.x) }
}
