import AppKit
import BrowserCore
import FileWorker

/// What is typed: into the fields of the top row, and every key.
extension BrowserController {
    // MARK: Fields

    func beginFinding(_ kind: Pane.Finding) {
        isInSidebar = false
        isTypingName = false
        let text = top.editing == .find ? top.typed : pane.finding?.text ?? ""
        top.content.findKind = kind
        if !text.isEmpty { pane.find(kind, text) }
        top.edit(.find, text)
        if area.mustPlace(pane) { layout() }
    }
    func isSearching(in pane: Pane) -> Bool { pane.finding?.kind == .search || pane === self.pane && top.editing == .find && top.content.findKind == .search }
    /// Another text for the search, from the bar above the finds.
    func search(_ text: String) {
        if top.editing == .find { top.replaceTyped(text) }
        if text.isEmpty, top.editing != .find { return pane.stopFinding() }
        pane.find(.search, text)
    }

    func typed(_ field: TopBar.Field, _ text: String) {
        switch field {
        case .find:
            pane.find(top.content.findKind, text)
            if isTypingName, text.isEmpty { leftField(.find, "", .escape); return }
            if top.content.findKind == .filter, let row = pane.shown.row(startingWith: text) { moveTo(row) }
        case .pattern: break
        case .path: offerPaths(text)
        }
    }

    func leftField(_ field: TopBar.Field, _ text: String, _ how: TopBar.Leaving) {
        suggestions.isHidden = true
        switch field {
        case .path:
            top.stopEditing()
            if how == .enter { open(typed: text) }
        case .find:
            // Nothing is found yet: Return can be pressed again when something is.
            if how == .enter, isNormal, !text.isEmpty, pane.shown.count == 0 { return }
            if how == .escape || text.isEmpty { pane.stopFinding() }
            top.stopEditing()
            if pane.shown.cursor == nil { pane.shown.setCursor(0) }
            if area.mustPlace(pane) { layout() }
            showSelection()
            // With the usual keys one Return is enough. In Vim's way the first one only leaves the field.
            if how == .enter, isNormal, !text.isEmpty { run(.open) }
        case .pattern:
            top.stopEditing()
            guard how == .enter, !text.isEmpty else { return }
            pane.shown.select(NameTest(pattern: text))
            showSelection()
            if pane.shown.selectedCount == 0 { say("No items match “\(text)”") }
        }
    }

    private func offerPaths(_ text: String) {
        let folder = pane.folder, home = app.surroundings.home, isLonger = text.count > lastPath.count && !text.hasSuffix("/")
        lastPath = text
        let asked = Paths.expand(text.hasSuffix("/") ? text : Paths.parent(Paths.expand(text, from: folder, home: home)) ?? "/", from: folder, home: home), mayLook = text.isEmpty || app.mayLook(into: asked)
        DispatchQueue.global(qos: .userInitiated).async {
            let all = mayLook ? Paths.completions(of: text, from: folder, home: home) : []
            DispatchQueue.main.async { [weak self] in
                // By now more may have been typed.
                guard let self, self.top.editing == .path, self.lastPath == text else { return }
                self.suggestions.items = all
                self.suggestions.chosen = nil
                self.suggestions.isHidden = all.isEmpty
                self.placeSuggestions()
                // Behind a "/" nothing of the next name is typed yet: Return goes to the folder that stands there.
                if isLonger, let first = all.first { self.top.suggest(first) }
            }
        }
    }

    func placeSuggestions() {
        let box = top.pathRect
        suggestions.frame = CGRect(x: box.minX, y: box.maxY + 4, width: min(box.width, 420), height: suggestions.height)
    }

    /// Up, down and Tab go through the suggested paths.
    func pathKey(_ selector: Selector) -> Bool {
        let all = suggestions.items
        guard !suggestions.isHidden, !all.isEmpty else { return false }
        let now = suggestions.chosen
        switch selector {
        case #selector(NSResponder.moveDown(_:)): suggestions.chosen = min(all.count - 1, (now ?? -1) + 1)
        case #selector(NSResponder.moveUp(_:)): suggestions.chosen = max(0, (now ?? 1) - 1)
        case #selector(NSResponder.insertTab(_:)):
            let path = all[now ?? 0]
            top.replaceTyped(path)
            offerPaths(path)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            guard let now else { return false }
            leftField(.path, all[now], .enter)
            return true
        default: return false
        }
        top.replaceTyped(all[suggestions.chosen!])
        lastPath = all[suggestions.chosen!]
        return true
    }

    // MARK: Keys

    /// true if the key was used.
    func handle(_ event: NSEvent) -> Bool {
        isKeyHeld = event.isARepeat
        defer { isKeyHeld = false; sideways = 0 }
        let chords = KeyChord.possible(event)
        sideways = BrowserController.sideways(chords)
        isBackwards = chords.first?.modifiers.contains(.shift) == true
        if let until = deafUntil, !chords.contains(where: { $0.key == "escape" || !$0.modifiers.isDisjoint(with: [.command, .control]) }) {
            // When it was pressed counts, not when a busy program gets to it.
            let late = event.timestamp > 0 ? max(0, ProcessInfo.processInfo.systemUptime - event.timestamp) : 0
            if DispatchTime.now() < until + late { ignoreLetters(); return true }
            deafUntil = nil
        }
        if question == nil { acts += 1 }
        return overlayKey(event, chords) ?? fieldKey(event, chords) ?? gridKey(chords) ?? filesKey(event, chords)
    }
    func command(_ chords: [KeyChord], with modifiers: KeyChord.Modifiers = .command) -> Command? {
        chords.lazy.filter { !$0.modifiers.isDisjoint(with: modifiers) }.compactMap { self.app.keyMap.command(for: [$0]) }.first
    }
    /// A key that belongs to the text that is being written, such as Cmd+Up, which goes to its beginning. It must not come to the menu, where it means the files.
    private func leaveToText(_ event: NSEvent, _ command: Command) -> Bool {
        if command.isOfEditMenu { return false }
        if event.specialKey != nil || event.keyCode == 51 { (window.firstResponder as? NSTextView)?.interpretKeyEvents([event]) }
        return true
    }

    /// Something lies over the window. Nil if nothing does.
    private func overlayKey(_ event: NSEvent, _ chords: [KeyChord]) -> Bool? {
        if let question {
            if let command = command(chords, with: [.command, .control]) {
                if [.quit, .close_window, .stop_change, .pause_change].contains(command) { run(command); return true }
                return question.content.field != nil && command.yieldsToText ? leaveToText(event, command) : true
            }
            // A key that is held down was meant for what came before.
            if isKeyHeld, question.content.field == nil { return true }
            return chords.contains(where: question.press)
        }
        if let sheet = renameSheet {
            if chords.contains(where: sheet.press) { return true }
            guard let command = command(chords, with: [.command, .control]) else { return false }
            if [.quit, .close_window].contains(command) { run(command); return true }
            return command.yieldsToText ? leaveToText(event, command) : true
        }
        guard keysView != nil || about != nil || palette != nil || info != nil else { return nil }
        let command = command(chords)
        if let info {
            guard let command else { chords.first.map(info.press); return true }
            if [.undo, .redo, .stop_change, .pause_change].contains(command) { run(command); return true }
        }
        if let palette {
            guard let command else { return false }
            if command.yieldsToText { return leaveToText(event, command) }
            if command == .open_in_tab, palette.openInTab() { return true }
        } else if command == nil, let keysView, let chord = chords.first {
            keysKey(keysView, chord)
            return true
        }
        let isAgain = command != nil && command == palette?.opener || command == .show_info && info != nil
        closeOverlays()
        if let command, !isAgain { run(command) }
        return true
    }

    /// A text is being written. Nil if none is, or if the key means the files.
    private func fieldKey(_ event: NSEvent, _ chords: [KeyChord]) -> Bool? {
        if let field = renaming?.field {
            guard let command = command(chords) else { return false }
            if command.yieldsToText { return leaveToText(event, command) }
            // The new name counts, as after a click somewhere else.
            field.finish()
            run(command)
            return true
        }
        guard let editing = top.editing else { return nil }
        if editing == .find, isNormal, !top.isBusyWithText, !top.typed.isEmpty, let command = command(chords, with: [.command, .control, .shift]) ?? chords.lazy.compactMap({ self.app.keyMap.command(for: [$0]) }).first {
            let ofFiles = isTypingName ? command.isArrow || [.copy_files, .cut_files, .trash].contains(command)
                : [.up, .down, .page_up, .page_down, .select_up, .select_down, .copy_files, .cut_files].contains(command)
            if ofFiles { top.stopEditing(); run(command); return true }
        }
        guard let command = command(chords) ?? chords.lazy.filter({ $0.key.count > 1 && $0.key.first == "f" && $0.key != "forwarddelete" }).compactMap({ self.app.keyMap.command(for: [$0]) }).first else { return false }
        if command.yieldsToText { return leaveToText(event, command) }
        if ![.filter, .search, .edit_path, .select_pattern].contains(command) { top.stopEditing(); suggestions.isHidden = true }
        run(command)
        return true
    }

    private func filesKey(_ event: NSEvent, _ chords: [KeyChord]) -> Bool {
        unsay()
        if let jumped, DispatchTime.now() < jumped.until, chords.contains(KeyChord("space")!) { jump(" "); return true }
        if let own = app.ownCommands.first(where: { $0.key.map(chords.contains) == true }) { run(own); return true }
        switch reader.press(chords, app.keyMap) {
        case .command(let command):
            showStatus()
            // There it opens, also where it changes the name of a file.
            run(isInSidebar && chords.contains { $0.key == "return" } ? .open : command)
            return true
        case .waiting, .dropped:
            showStatus()
            return true
        case .unknown:
            let isText = event.modifierFlags.isDisjoint(with: [.command, .control])
            if isText, isNormal { typeName(event, chords) }
            // A letter without a meaning does nothing, without the sound macOS makes for it.
            return isText
        }
    }

    var isNormal: Bool { look.settings.keyStyle == .normal }
    /// The field gets the key itself, so that accents and other scripts are put together as everywhere.
    private func typeName(_ event: NSEvent, _ chords: [KeyChord]) {
        let written = event.characters ?? "", text = pane.finding?.text ?? "", isBack = chords == [KeyChord("backspace")!]
        guard isBack ? !text.isEmpty : written.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value != 127 && !(0xF700...0xF8FF).contains($0.value) }) else { return }
        if look.settings.typing == .jump, pane.finding == nil { return jump(written) }
        beginFinding(pane.finding?.kind ?? (look.settings.typing == .search ? .search : .filter))
        isTypingName = true
        top.edit(.find, text, selectAll: false)
        (window.firstResponder as? NSTextView)?.interpretKeyEvents([event])
    }

    func jump(_ written: String) {
        let text = (jumped.flatMap { DispatchTime.now() < $0.until ? $0.text : nil } ?? "") + written
        jumped = (text, .now() + app.outside.typingTime)
        if let row = pane.shown.row(startingWith: text) { moveTo(row) } else { say("No item starts with “\(text)”") }
    }

    /// Gives what is open over the files the new colours. The page of shortcuts has nothing to lose and is closed.
    func colourOverlays() {
        for view in [renameSheet, palette, info, about] as [ZonedView?] { view?.look = look }
        keysView?.removeFromSuperview()
        keysView = nil
    }

    func closeOverlays() {
        keysView?.removeFromSuperview()
        about?.removeFromSuperview()
        palette?.removeFromSuperview()
        renameSheet?.removeFromSuperview()
        info?.stop()
        info?.removeFromSuperview()
        if palette != nil || renameSheet != nil { window.makeFirstResponder(nil) }
        (keysView, about, palette, renameSheet, info) = (nil, nil, nil, nil, nil)
    }
    func show(_ view: InfoView) {
        closeOverlays()
        top.stopEditing()
        view.onClose = { [weak self] in self?.closeOverlays() }
        putOver(view)
        info = view
        view.frame = root.bounds
    }

    func showAbout() {
        closeOverlays()
        top.stopEditing()
        let view = AboutView(look, app.outside)
        view.onClose = { [weak self] in self?.closeOverlays() }
        putOver(view)
        about = view
        view.frame = root.bounds
    }

    /// A list that is found by typing, over the window.
    func show(_ list: ChoiceView) {
        closeOverlays()
        top.stopEditing()
        list.onClose = { [weak self] in self?.closeOverlays() }
        putOver(list)
        palette = list
        list.frame = root.bounds
        list.takeKeys()
    }

    private func keysKey(_ view: KeysView, _ chord: KeyChord) {
        switch app.keyMap.command(for: [chord]) {
        case .down: view.scrollBy(0.2)
        case .up: view.scrollBy(-0.2)
        case .half_page_down, .page_down, .quick_preview: view.scrollBy(0.8)
        case .half_page_up, .page_up: view.scrollBy(-0.8)
        default: closeOverlays()
        }
    }
}
