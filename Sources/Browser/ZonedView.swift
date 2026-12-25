import AppKit
import BrowserCore

/// A part of a view that can be clicked.
struct Zone {
    var rect: CGRect
    /// Shown when the pointer rests on it, and read aloud by screen readers.
    var name: String
    /// Screen readers say "selected" for the tab in front, the place you are in and so on.
    var isOn = false
    var isEnabled = true
    var tip: String?
    var action: @MainActor () -> Void
    /// For the middle mouse button.
    var other: (@MainActor () -> Void)?
    var menu: (@MainActor () -> NSMenu?)?
    /// For zones that can move by themselves while the button is down: the click belongs to what was pressed, wherever that is by then.
    var id: String?
}

/// A view that draws itself and has zones. It does the clicks, the light under the pointer, the hints
/// and the elements for screen readers, so that the views only say where their zones are.
@MainActor class ZonedView: NSView {
    var look: Look { didSet { rebuild() } }
    private(set) var zones: [Zone] = []
    private(set) var hovered: Int?
    private var pressed: (index: Int, zone: Zone)?
    private var elements: [ZoneElement] = []

    init(_ look: Look) {
        self.look = look
        super.init(frame: .zero)
        // Without this macOS keeps the old picture stretched while the size changes.
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    /// The zones for the present size and state.
    func makeZones() -> [Zone] { [] }
    func paint(_ p: Painter) {}

    /// To be called after every change of what the view shows.
    func rebuild() {
        zones = makeZones()
        if let h = hovered, h >= zones.count { hovered = nil }
        removeAllToolTips()
        for zone in zones { addToolTip(zone.rect, owner: self, userData: nil) }
        needsDisplay = true
    }

    override func setFrameSize(_ size: NSSize) {
        let changed = size != frame.size
        super.setFrameSize(size)
        if changed { rebuild() }
    }

    override func draw(_ dirty: NSRect) { Painter(look).map(paint) }

    func zone(at point: CGPoint) -> Int? { zones.lastIndex { $0.rect.contains(point) } }
    private func zone(_ event: NSEvent) -> Int? { zone(at: convert(event.locationInWindow, from: nil)) }

    // MARK: Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { hover(zone(event)) }
    override func mouseEntered(with event: NSEvent) { hover(zone(event)) }
    override func mouseExited(with event: NSEvent) { hover(nil) }
    private func hover(_ new: Int?) {
        let new = new.flatMap { zones[$0].isEnabled ? $0 : nil }
        guard new != hovered else { return }
        hovered = new
        needsDisplay = true
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        pressed = zone(event).map { ($0, zones[$0]) }
        if pressed == nil { pressedNothing(event) }
    }
    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        guard let pressed else { return }
        if let id = pressed.zone.id {
            guard pressed.zone.rect.contains(convert(event.locationInWindow, from: nil)), let now = zones.first(where: { $0.id == id }), now.isEnabled else { return }
            return now.action()
        }
        guard zone(event) == pressed.index, zones.indices.contains(pressed.index), zones[pressed.index].isEnabled else { return }
        zones[pressed.index].action()
    }
    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2, let i = zone(event) else { return super.otherMouseUp(with: event) }
        zones[i].other?()
    }
    override func menu(for event: NSEvent) -> NSMenu? { zone(event).flatMap { zones[$0].menu?() } }
    /// A press beside all zones.
    func pressedNothing(_ event: NSEvent) {}

    @objc func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        zone(at: point).map { zones[$0].tip ?? zones[$0].name } ?? ""
    }

    // MARK: Screen readers

    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? {
        while elements.count < zones.count { elements.append(ZoneElement()) }
        elements.removeLast(elements.count - zones.count)
        for (element, zone) in zip(elements, zones) { element.show(zone, in: self) }
        return elements + (super.accessibilityChildren() ?? [])
    }
}

@MainActor final class ZoneElement: NSAccessibilityElement {
    private var action: (@MainActor () -> Void)?, showMenu: (@MainActor () -> Bool)?
    func show(_ zone: Zone, in view: NSView) {
        action = zone.isEnabled ? zone.action : nil
        showMenu = { [weak view] in
            guard let view, let app = (view.window as? BrowserWindow)?.controller?.app, let menu = zone.menu?() else { return false }
            app.popUp(menu, around: zone.rect, in: view)
            return true
        }
        setAccessibilityParent(view)
        setAccessibilityRole(.button)
        setAccessibilityLabel(zone.name)
        setAccessibilityEnabled(zone.isEnabled)
        setAccessibilitySelected(zone.isOn)
        setAccessibilityFrameInParentSpace(CGRect(x: zone.rect.minX, y: view.bounds.height - zone.rect.maxY, width: zone.rect.width, height: zone.rect.height))
    }
    override func accessibilityPerformPress() -> Bool {
        action?()
        return action != nil
    }
    override func accessibilityPerformShowMenu() -> Bool { showMenu?() == true }
}
