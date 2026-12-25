import AppKit
import BrowserCore

/// An open menu with its submenus: what the pointer and the keys do in it. It behaves like the menus of macOS, and MenuView draws it in the look of the program.
/// The window it belongs to keeps the keyboard focus. Every event comes here first, so nothing behind the menu hears of a key or a click while it is open.
@MainActor final class PopUpMenu: NSObject {
    /// The menu and the submenus that are open, each beside the one before it.
    private(set) var levels: [MenuView] = []
    /// The window of each.
    private var panels: [MenuPanel] = []
    var isOpen: Bool { !levels.isEmpty }
    var onClose: () -> Void = {}
    /// How long the pointer stays on an entry before its submenu opens, and how long it may rest on its way into a submenu; in seconds.
    static let pause = 0.15, rest = 0.3
    /// A button that is let go sooner than this was only clicked; in seconds.
    static let click = 0.25

    private let look: Look
    private let outside: Outside
    private let screen: CGRect
    private let window: NSWindow

    /// Below `rect`, which is on the screen.
    init(_ menu: NSMenu, _ look: Look, _ outside: Outside, around rect: CGRect, over window: NSWindow, isPressed: Bool = false) {
        (self.look, self.outside, self.window) = (look, outside, window)
        screen = outside.screen(around: rect)
        opened = isPressed ? (CGPoint(x: rect.midX, y: rect.midY), .now()) : nil
        super.init()
        fill(menu)
        open(menu) { MenuPlace.below(rect, $0.fittingPlace, in: screen) }
        if let view = levels.first, let now = view.items.firstIndex(where: { $0.state == .on }) { view.reveal(now) }
        listen()
    }

    private func fill(_ menu: NSMenu) {
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
    }
    private func open(_ menu: NSMenu, _ place: (MenuView) -> CGRect) {
        let view = MenuView(menu, look, isStrong: outside.wantsContrast)
        guard !view.items.isEmpty else { return }
        view.onPointer = { [weak self] event in self?.point(at: PopUpMenu.place(event)) }
        view.onPress = { [weak self, weak view] i in view.flatMap { view in self?.levels.firstIndex(of: view) }.map { self?.press($0, i) == true } ?? false }
        let panel = MenuPanel(view, place(view), look)
        levels.append(view)
        panels.append(panel)
        guard outside.showsWindows else { return }
        Motion.appear(panel, look)
        panel.orderFrontRegardless()
        NSAccessibility.post(element: view, notification: .init(rawValue: "AXMenuOpened"))
    }

    // MARK: Closing

    @objc func close() {
        guard isOpen else { return }
        stopTimers()
        NotificationCenter.default.removeObserver(self)
        keep(0)
        if !isPressedOutside { stopListening() }
        onClose()
    }
    /// Only so many of the open menus, from the first one.
    private func keep(_ count: Int) {
        while levels.count > count {
            let view = levels.removeLast()
            if outside.showsWindows { NSAccessibility.post(element: view, notification: .init(rawValue: "AXMenuClosed")) }
            panels.removeLast().close()
        }
        levels.last?.isBehind = false
    }

    // MARK: Events

    private var monitors: [Any] = []
    private func listen() {
        for (name, object) in [(NSWindow.didResignKeyNotification, window), (NSWindow.willCloseNotification, window), (NSApplication.didResignActiveNotification, nil), (NSMenu.didBeginTrackingNotification, nil)] as [(Notification.Name, Any?)] {
            NotificationCenter.default.addObserver(self, selector: #selector(close), name: name, object: object)
        }
        guard outside.showsWindows else { return }
        NSCursor.arrow.set()
        // It holds this menu until the button that closed it is up again.
        let all: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged, .mouseMoved, .mouseEntered, .scrollWheel]
        monitors = [NSEvent.addLocalMonitorForEvents(matching: all) { event in self.handle(event) ? nil : event },
                    // A click in another program, which may leave this one in front, such as one in the bar at the top of the screen.
                    NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in self?.close() }].compactMap { $0 }
        // The right button works in a window behind others, too.
        if !window.isKeyWindow { NSApp.activate(); window.makeKeyAndOrderFront(nil) }
    }
    private func stopListening() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    private static func place(_ event: NSEvent) -> CGPoint { event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow }

    /// true if nobody else shall get the event.
    func handle(_ event: NSEvent) -> Bool {
        guard isOpen else { return restOfPress(event) }
        let at = PopUpMenu.place(event)
        switch event.type {
        case .keyDown: press(event)
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: point(at: at)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            opened = nil
            let isOutside = level(at: at) == nil
            // The right button outside opens the next menu, so the window gets it.
            if isOutside, event.asksForMenu { close(); return false }
            isPressedOutside = isOutside
            if isOutside { close() } else { point(at: at); openSubmenu(at: at) }
        case .leftMouseUp, .rightMouseUp, .otherMouseUp: release(at: at)
        case .scrollWheel: scroll(event, at)
        // Nothing behind the menu lights up under the pointer.
        case .mouseEntered: break
        default: return false
        }
        return true
    }

    /// A click outside only closes the menu. What follows of it, until the button is up, is of no use to the window either.
    private var isPressedOutside = false
    private func restOfPress(_ event: NSEvent) -> Bool {
        guard isPressedOutside else { return false }
        switch event.type {
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: return true
        case .leftMouseUp, .rightMouseUp, .otherMouseUp: break
        default: return false
        }
        isPressedOutside = false
        stopListening()
        return true
    }

    // MARK: Pointer

    private func level(at p: CGPoint) -> Int? { levels.lastIndex { $0.place.contains(p) } }
    /// Where and when the button was pressed that opened the menu, until it is let go.
    private var opened: (at: CGPoint, time: DispatchTime)?

    private func release(at p: CGPoint) {
        let start = opened
        opened = nil
        // It was a click, and the menu stays.
        if let start, hypot(p.x - start.at.x, p.y - start.at.y) < 5 || .now() < start.time + PopUpMenu.click { return }
        guard let n = level(at: p) else { return close() }
        if let i = levels[n].row(at: p), levels[n].items[i].submenu == nil { press(n, i) }
    }

    private var opening: Timer?, resting: Timer?, scrolling: Timer?
    private func after(_ seconds: Double, repeats: Bool = false, _ act: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: repeats) { _ in MainActor.assumeIsolated(act) }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
    private func stopTimers() { [opening, resting, scrolling].forEach { $0?.invalidate() } }

    private func point(at p: CGPoint) {
        resting?.invalidate()
        scrolling?.invalidate()
        guard let n = level(at: p) else {
            // Beside all menus nothing is marked, but a submenu stays open.
            if levels.last?.lit != nil { opening?.invalidate(); levels.last?.lit = nil }
            return
        }
        let view = levels[n], isOnItsWay = isOnItsWay(p, from: n)
        if let way = view.way(at: p) {
            scrolling = after(0.05, repeats: true) { [weak self, weak view] in
                view?.scrollOneEntry(way)
                // At the end the pointer is on an entry again.
                if view?.way(at: p) != way { self?.point(at: p) }
            }
            return
        }
        let i = view.row(at: p).flatMap { view.canBeChosen($0) ? $0 : nil }
        if i != view.lit, isOnItsWay {
            resting = after(PopUpMenu.rest) { [weak self] in self?.mark(n, i) }
        } else { mark(n, i) }
    }
    private func mark(_ n: Int, _ i: Int?) {
        guard levels.indices.contains(n) else { return }
        // Back on the entry whose submenu is open: that one stays, without its own submenus.
        if levels[n].lit == i { keep(n + 2); light(n, i); return }
        keep(n + 1)
        light(n, i)
        opening?.invalidate()
        if i.map({ levels[n].items[$0].submenu != nil }) == true { opening = after(PopUpMenu.pause) { [weak self] in self?.openSubmenu(n) } }
    }

    /// Whether the pointer goes from this menu towards its open submenu. It is looked at again after every few points of the way.
    private var from = CGPoint.zero, goesToSubmenu = true
    private func isOnItsWay(_ p: CGPoint, from n: Int) -> Bool {
        guard n + 1 < levels.count else { from = p; goesToSubmenu = true; return false }
        if hypot(p.x - from.x, p.y - from.y) >= 4 {
            goesToSubmenu = MenuPlace.isBetween(p, from, and: levels[n + 1].place)
            from = p
        }
        return goesToSubmenu
    }

    /// Two fingers that only touch, or press for the right button, move a little.
    private var scrolled: CGFloat = 0
    private func scroll(_ event: NSEvent, _ p: CGPoint) {
        let y = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 20)
        if let n = level(at: p) {
            levels[n].scroll(by: -y)
            return point(at: p)
        }
        // What is left of a scroll that began before the menu was opened.
        guard event.momentumPhase.isEmpty else { return }
        scrolled += abs(y)
        if scrolled > 5 { close() }
    }

    // MARK: Choosing

    /// The marked entry, for screen readers.
    var focus: Any? { active.flatMap { view in view.lit.flatMap(view.entry) } }
    /// The menu the keys belong to: the last one with a mark.
    private var active: MenuView? { levels.last { $0.lit != nil } ?? levels.last }

    /// Marks an entry of a menu. The submenus beside it stay, but nothing is marked in them.
    private func light(_ n: Int, _ i: Int?) {
        let isNew = levels[n].lit != i
        levels[n].lit = i
        levels.dropFirst(n + 1).forEach { $0.lit = nil }
        for (k, view) in levels.enumerated() { view.isBehind = k < n }
        guard isNew, outside.showsWindows, let entry = i.flatMap(levels[n].entry) else { return }
        NSAccessibility.post(element: entry, notification: .init(rawValue: "AXMenuItemSelected"))
        NSAccessibility.post(element: entry, notification: .focusedUIElementChanged)
    }

    private func openSubmenu(at p: CGPoint) { if let n = level(at: p), let i = levels[n].row(at: p), i == levels[n].lit { openSubmenu(n) } }
    /// Of the marked entry.
    private func openSubmenu(_ n: Int) {
        guard n == levels.count - 1, let i = levels[n].lit, let submenu = levels[n].items[i].submenu else { return }
        opening?.invalidate()
        fill(submenu)
        // macOS may let other things happen while it looks for services, also that this menu is closed.
        guard n == levels.count - 1, levels[n].lit == i else { return }
        // The frames of both lie on each other.
        let entry = levels[n].placeOnScreen(i).insetBy(dx: 1, dy: 0)
        open(submenu) { MenuPlace.besideEntry(entry, $0.fittingPlace, padding: $0.padding, in: screen) }
    }

    /// Runs an entry, or opens its submenu.
    @discardableResult private func press(_ n: Int, _ i: Int) -> Bool {
        let view = levels[n], item = view.items[i]
        guard view.canBeChosen(i) else { return false }
        if item.submenu != nil {
            mark(n, i)
            openSubmenu(n)
            return levels.count > n + 1
        }
        close()
        view.content.performActionForItem(at: view.content.index(of: item))
        return true
    }

    // MARK: Keys

    /// What was typed to jump to an entry, and until when more letters belong to it.
    private var typed: (text: String, until: DispatchTime) = ("", .now())

    private func press(_ event: NSEvent) {
        // What the pointer began is over.
        stopTimers()
        let chords = KeyChord.possible(event)
        guard let view = active, let n = levels.firstIndex(of: view), let chord = chords.first else { return }
        if !event.modifierFlags.isDisjoint(with: [.command, .control]) { return pressShortcut(chords) }
        switch chord.key {
        case "escape": close()
        case "down": move(n, 1, round: true)
        case "up": move(n, -1, round: true)
        case "home": move(n, -view.items.count)
        case "end": move(n, view.items.count)
        case "pagedown": move(n, view.page)
        case "pageup": move(n, -view.page)
        case "right": if view.lit.map({ view.items[$0].submenu != nil }) == true { enterSubmenu(n) }
        // One that the pointer opened, in which nothing is marked yet.
        case "left" where levels.count > n + 1: keep(n + 1)
        case "left": if n > 0 { keep(n); light(n - 1, levels[n - 1].lit) }
        case "space" where isTyping && jump(n, " "): break
        case "return", "space": if let i = view.lit { if view.items[i].submenu != nil { enterSubmenu(n) } else { press(n, i) } }
        default: if chord.key.count == 1, let letter = event.characters { jump(n, letter) }
        }
    }

    private func enterSubmenu(_ n: Int) {
        openSubmenu(n)
        if levels.count > n + 1 { move(n + 1, 1) }
    }

    /// To the next entry that can be chosen, over the others.
    private func move(_ n: Int, _ step: Int, round: Bool = false) {
        let view = levels[n], all = view.items.indices.filter(view.canBeChosen)
        guard let first = all.first, let last = all.last else { return }
        var new = step > 0 ? first : last
        if let now = view.lit {
            if abs(step) > 1 { new = step > 0 ? all.last { $0 <= now + step } ?? last : all.first { $0 >= now + step } ?? first }
            else { new = (step > 0 ? all.first { $0 > now } : all.last { $0 < now }) ?? (round ? new : now) }
        } else if abs(step) > 1 { new = step > 0 ? last : first }
        choose(n, new)
    }
    private func choose(_ n: Int, _ i: Int) {
        if levels[n].lit != i { keep(n + 1) }
        light(n, i)
        levels[n].reveal(i)
    }

    private var isTyping: Bool { !typed.text.isEmpty && DispatchTime.now() < typed.until }
    /// To the next entry that begins with what was typed. false if there is none.
    @discardableResult private func jump(_ n: Int, _ letter: String) -> Bool {
        let view = levels[n], text = isTyping ? typed.text + letter : letter, start = NameTest(start: text), now = view.lit ?? -1
        let all = view.items.indices.filter { view.canBeChosen($0) && start.accepts(view.items[$0].title) }
        // The first letter goes on from the marked entry; with more of them the marked one may be meant already.
        guard let new = all.first(where: { text == letter ? $0 > now : $0 >= now }) ?? all.first else { return false }
        typed = (text, .now() + outside.typingTime)
        choose(n, new)
        return true
    }

    /// The shortcut of an entry works while its menu is open. No other one does.
    private func pressShortcut(_ chords: [KeyChord]) {
        for (n, view) in levels.enumerated().reversed() {
            if let i = view.items.firstIndex(where: { item in chords.contains { item.shortcuts.contains([$0]) } }) { press(n, i); return }
        }
    }
}
