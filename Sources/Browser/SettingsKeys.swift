import AppKit
import BrowserCore

/// The page with all commands: their keys are changed by pressing them.
extension SettingsController {
    struct Recording {
        let command: Command
        /// The key that is replaced; nil for one more.
        var replaces: Int?
        var keys: KeySequence = []
        /// Why what was pressed can't be used.
        var problem: String?
        /// Commands that have this key now.
        var owners: [Command] = []
        /// With Vim keys a second letter may follow.
        var timer: Timer?
    }
    private var isVim: Bool { settings.keyStyle == .vim }
    static func id(_ command: Command) -> String { "keys." + command.rawValue }

    /// The commands that fit, in their groups.
    func commands(_ test: NameTest, isFound: Bool) -> [SettingsList.Card] {
        var cards: [SettingsList.Card] = []
        if !isFound {
            let count = settings.keys.count
            cards.append(.init(lines: [.init(id: "keys", title: count == 0 ? "" : "\(count) custom shortcut\(count == 1 ? "" : "s")", help: "Click a shortcut to change it. Point at a row to add another.", parts: count == 0 ? [] : [
                Part(kind: .button("Reset All to Defaults"), name: "Reset All to Defaults", act: { [weak self] _ in self?.resetKeys() }),
            ])]))
        }
        for group in Command.Group.allCases {
            let all = Command.all.filter { command in
                guard command.info.group == group else { return false }
                let keys = app.keyMap.keys(for: command)
                return test.accepts((["Keyboard shortcuts keys", group.rawValue, group.former, command.title, command.rawValue] + command.otherWords + keys.flatMap { [$0.spelled, $0.written, $0.symbols] }).joined(separator: " "))
            }
            guard !all.isEmpty else { continue }
            var card = SettingsList.Card(title: (isFound ? "Keyboard Shortcuts  ·  " : "") + group.rawValue, lines: all.map { line($0) })
            if isFound { card.open = { [weak self] in self?.open(all[0]) } }
            cards.append(card)
        }
        return cards
    }
    private func open(_ command: Command) {
        open(pages.firstIndex { $0.id == "keyboard" }!)
        list.focus(on: SettingsController.id(command))
        list.leaveFocus()
    }

    private func line(_ command: Command) -> SettingsList.Line {
        var line = SettingsList.Line(id: SettingsController.id(command), title: command.title, isTight: true)
        let keys = app.keyMap.keys(for: command), title = command.title
        line.parts = keys.enumerated().map { i, one in
            if let recording, recording.command == command, recording.replaces == i { return waiting(recording) }
            return Part(kind: .keys(one.spelled, isWaiting: false), name: "\(title), \(one.spelled.replacingOccurrences(of: " + ", with: " "))", tip: "Click to change", act: { [weak self] _ in self?.wait(command, i) },
                        remove: { [weak self] in self?.remove(command, i) })
        }
        if let recording, recording.command == command {
            if recording.replaces == nil { line.parts.append(waiting(recording)) }
            if !recording.owners.isEmpty { line.parts.append(Part(kind: .button("Use Here"), name: "Use for \(title)", act: { [weak self] _ in self?.useKeys() })) }
            if let i = recording.replaces, recording.owners.isEmpty { line.parts.append(Part(kind: .button("Remove"), name: "Remove shortcut", act: { [weak self] _ in self?.remove(command, i) })) }
            line.parts.append(Part(kind: .button("Cancel"), name: "Cancel", act: { [weak self] _ in self?.stopRecording() }))
            if let problem = recording.problem { line.help = problem + ". Try another one."; line.isWarning = true }
            if let owner = recording.owners.first {
                let others = recording.owners.count - 1
                line.help = "\(recording.keys.spelled) is already used by “\(owner.title)”" + (others > 0 ? " and \(others) more" : "") + "."
                line.isWarning = true
            }
        } else {
            let add: @MainActor (CGRect) -> Void = { [weak self] _ in self?.wait(command, nil) }
            if keys.isEmpty { line.parts = [Part(kind: .none, name: "\(title), no shortcut", tip: "Click to add one", act: add)] }
            line.parts.insert(Part(kind: .add("Add Shortcut"), name: "\(title), add shortcut", tip: "", act: add), at: 0)
        }
        if settings.keys[command] != nil {
            line.reset = Part(kind: .reset, name: "\(title), reset to default", tip: "Reset to Default", act: { [weak self] _ in self?.write([command: nil]) })
        }
        return line
    }
    private func waiting(_ recording: Recording) -> Part {
        let text = recording.keys.isEmpty ? "Press a shortcut" : recording.owners.isEmpty ? recording.keys.spelled + " …" : recording.keys.spelled
        return Part(kind: .keys(text, isWaiting: true), name: "Press a shortcut for \(recording.command.title)")
    }

    // MARK: Pressing a key

    private func wait(_ command: Command, _ replaces: Int?) {
        recording?.timer?.invalidate()
        recording = Recording(command: command, replaces: replaces)
        window.makeFirstResponder(nil)
        show()
    }
    private func stopRecording() {
        recording?.timer?.invalidate()
        recording = nil
        show()
    }

    func record(_ possible: [KeyChord]) {
        guard var now = recording, let chord = KeyChord.chosen(possible) else { return }
        now.timer?.invalidate()
        if chord == KeyChord("escape")! { return stopRecording() }
        // After a key that is taken the next one is tried from the beginning.
        let begun = now.owners.isEmpty ? now.keys : []
        now = Recording(command: now.command, replaces: now.replaces)
        if let taken = chord.takenBy { now.problem = taken } else if chord.isText, !isVim { now.problem = "A letter alone types a name. Hold Cmd or Ctrl as well, or choose the Vim shortcut style above" } else { now.keys = begun + [chord] }
        recording = now
        if isVim, now.keys.count == 1, chord.isText {
            recording?.timer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.finishRecording() } }
        } else if now.problem == nil { return finishRecording() }
        show()
    }
    private func finishRecording() {
        guard let now = recording else { return }
        recording?.owners = app.keyMap.commands(collidingWith: now.keys).filter { $0 != now.command }
        if recording?.owners.isEmpty == true { useKeys() } else { show() }
    }

    // MARK: Writing

    /// The key goes to this command, and away from those that have it.
    private func useKeys() {
        guard let now = recording else { return }
        var keys = app.keyMap.keys(for: now.command), new: [Command: [KeySequence]?] = [:]
        if let i = now.replaces, keys.indices.contains(i) { keys[i] = now.keys } else { keys.append(now.keys) }
        // Of two that begin alike only one can work.
        new[now.command] = keys.enumerated().filter { i, key in key == now.keys ? i == keys.firstIndex(of: key) : !key.collides(with: now.keys) }.map(\.element)
        // Usual keys give way by themselves; only those in the file have to be taken out of it.
        for owner in now.owners { if let own = settings.keys[owner] { new[owner] = own.filter { !$0.collides(with: now.keys) } } }
        recording = nil
        write(new)
    }
    private func remove(_ command: Command, _ i: Int) {
        var keys = app.keyMap.keys(for: command)
        guard keys.indices.contains(i) else { return }
        keys.remove(at: i)
        stopRecording()
        write([command: keys])
    }
    private func resetKeys() {
        let all = settings.keys.mapValues { _ in [KeySequence]?.none }
        write(all)
    }
    private func write(_ keys: [Command: [KeySequence]?]) {
        change(keys.sorted { $0.key.rawValue < $1.key.rawValue }.map { command, keys in
            let isUsual = keys == nil || keys == settings.usualKeys(command)
            return .init(section: "keys", name: command.rawValue, value: isUsual ? nil : SettingRow.write(keys!.map(\.written)))
        })
    }
}
