import Foundation

/// Everything that can be set, with its usual value. The table in SettingsTable.swift gives each one a
/// name in config.toml, a check and a help text.
public struct Settings: Equatable, Sendable {
    public enum Keys: String, CaseIterable, Sendable { case normal, vim }
    public enum Typing: String, CaseIterable, Sendable { case filter, search, jump }
    public enum Return: String, CaseIterable, Sendable { case open, rename }
    public enum DoubleClick: String, CaseIterable, Sendable { case here, tab }
    public enum Side: String, CaseIterable, Sendable { case right, left }
    public enum Appearance: String, CaseIterable, Sendable { case auto, light, dark }
    public enum Icons: String, CaseIterable, Sendable { case simple, system }
    public enum View: String, CaseIterable, Codable, Sendable { case list, columns, grid }
    public enum Cut: String, CaseIterable, Sendable { case middle, end }
    public enum Clock: String, CaseIterable, Sendable { case h24 = "24h", h12 = "12h" }
    public enum Column: String, CaseIterable, Codable, Sendable {
        case kind, size, changed, created, added, items, tags, permissions, owner
        /// These are not in what is read of a folder, so each item is asked for them when it is first seen; and nothing is sorted by them.
        public var isAsked: Bool { [.items, .tags, .permissions, .owner].contains(self) }
        public var title: String {
            switch self {
            case .changed: "Date Modified"
            case .created: "Date Created"
            case .added: "Date Added"
            default: rawValue.prefix(1).uppercased() + rawValue.dropFirst()
            }
        }
    }

    /// Puts a column where another one is; that one makes room.
    public mutating func move(_ column: Column, to other: Column) {
        guard column != other, let from = columns.firstIndex(of: column), let to = columns.firstIndex(of: other) else { return }
        columns.remove(at: from)
        columns.insert(column, at: to)
    }
    /// Shows a column at the end, or takes it away.
    public mutating func turn(_ column: Column) { if columns.contains(column) { columns.removeAll { $0 == column } } else { columns.append(column) } }

    public var startIn = "home"
    public var keyStyle = Keys.normal
    public var typing = Typing.filter
    public var singleClick = false
    public var doubleClick = DoubleClick.here
    public var returnKey = Return.open
    public var newTabInFront = true
    public var recentPlaces = true
    public var terminal = "Terminal"
    public var terminalCommand: [String] = []

    public var appearance = Appearance.auto
    /// "auto", "theke", or the name of a palette.
    public var palette = "auto"
    /// Empty, or a colour such as "#8fb8a8".
    public var accent = ""
    public var font = ""
    public var fontSize = 13.0
    public var monoFont = ""
    public var icons = Icons.simple
    public var cornerRadius = 10.0
    /// Around the panel with the files.
    public var spacing = 8.0
    /// Of the window around it, in percent.
    public var transparency = 0.0
    public var tabsAlways = true
    public var statusLine = true
    public var pathInFull = false
    public var motion = true

    public var view = View.list
    public var rowHeight = 32.0
    public var iconSize = 18.0
    public var columns: [Column] = [.kind, .size, .changed]
    public var widths: [Column: Double] = [.kind: 110, .size: 80, .changed: 130, .created: 130, .added: 130, .items: 70, .tags: 130, .permissions: 100, .owner: 100]
    public var sortBy = Sort.Key.name
    public var sortReversed = false
    public var foldersFirst = true
    public var hiddenLast = false
    public var group = Grouping.none
    public var showHidden = false
    /// Off: a view, order or grouping that is chosen counts for all folders.
    public var rememberPerFolder = false
    public var longNames = Cut.middle
    public var dates = Wording.Dates.friendly
    public var clock = Clock.h24
    public var sizes = Wording.Units.decimal

    /// Of the pictures in the grid, in points.
    public var gridSize = 72.0
    public var listPictures = false

    public var millerWidth = 220.0
    public var millerRowHeight = 29.0
    public var millerParents = true

    public var sidebar = true
    public var sidebarWidth = 200.0
    public var places = ["home", "desktop", "documents", "downloads", "pictures", "trash"]
    public var disks = true

    public var preview = true
    public var previewWidth = 290.0
    public var previewSide = Side.right
    /// Off until the owner of the files wants it.
    public var fileChanges = false
    public var askBeforeTrash = false
    /// For those commands, where they are shown.
    public static let whyOff = "Changing files is turned off"
    public func isOff(_ command: Command) -> Bool { command.changesFiles && !fileChanges }
    public enum DiskImages: String, CaseIterable, Sendable { case folded, all, none }
    public var diskImages = DiskImages.folded
    public var previewText = true
    public var previewPictures = true

    public var searchLimit = 10_000.0

    public var keys: [Command: [KeySequence]] = [:]
    public var colors = ColorChoice()

    public init() {}

    public var sort: Sort { Sort(key: sortBy, reversed: sortReversed, foldersFirst: foldersFirst, hiddenLast: hiddenLast) }
    public var wording: Wording { Wording(dates: dates, clock24: clock == .h24, units: sizes) }
    public var keyMap: KeyMap { KeyMap(own: keys, vim: keyStyle == .vim, returnRenames: returnRenames) }
    private var returnRenames: Bool { returnKey == .rename && fileChanges }
    /// The keys a command has unless [keys] says something else.
    public func usualKeys(_ command: Command) -> [KeySequence] { KeyMap.usual(command, vim: keyStyle == .vim, returnRenames: returnRenames) }

    /// Reads config.toml. One mistake anywhere and nothing of it counts, so the window never shows half a change.
    public static func parse(_ text: String) throws -> Settings {
        let document: (values: [String: TOMLValue], lines: [String: Int])
        do { document = try TOMLParser.parse(text) } catch let error as TOMLError { throw Mistakes(error) }
        var settings = Settings()
        var mistakes: [(key: String, message: String)] = []
        for (section, value) in document.values {
            guard let table = value.table else {
                mistakes.append((section, "\"\(section)\" stands outside of a section such as [list]"))
                continue
            }
            switch section {
            case "keys": settings.readKeys(table, document.lines, &mistakes)
            case "colors": settings.colors = ColorChoice(table, under: section, mistakes: &mistakes)
            default:
                let rows = SettingRow.all.filter { $0.section == section }
                guard !rows.isEmpty else {
                    mistakes.append((section, "there is no section [\(section)]" + Nearest.hint(section, SettingRow.sections + ["keys", "colors"])))
                    continue
                }
                for (name, value) in table {
                    let key = section + "." + name
                    guard let row = rows.first(where: { $0.name == name }) else {
                        mistakes.append((key, "[\(section)] has no \"\(name)\"" + Nearest.hint(name, rows.map(\.name))))
                        continue
                    }
                    if !row.read(value, &settings) { mistakes.append((key, "\"\(name)\" must be \(row.accepts)")) }
                }
            }
        }
        if let all = Mistakes(mistakes, lines: document.lines) { throw all }
        return settings
    }

    private mutating func readKeys(_ table: [String: TOMLValue], _ lines: [String: Int], _ mistakes: inout [(key: String, message: String)]) {
        var used: [(KeySequence, Command)] = []
        // In the order of the file, so that the later of two equal keys is the one called a mistake.
        for (name, value) in table.sorted(by: { (lines["keys." + $0.key] ?? 0, $0.key) < (lines["keys." + $1.key] ?? 0, $1.key) }) {
            let place = "keys." + name
            guard let command = Command(rawValue: name) else {
                mistakes.append((place, "there is no command \"\(name)\"" + Nearest.hint(name, Command.all.map(\.rawValue))))
                continue
            }
            guard let texts = value.string.map({ [$0] }) ?? value.array.flatMap({ all in
                let strings = all.compactMap(\.string)
                return strings.count == all.count ? strings : nil
            }) else {
                mistakes.append((place, "\"\(name)\" must be a key such as \"cmd+t\", or a list of them"))
                continue
            }
            var sequences: [KeySequence] = []
            for text in texts {
                guard let sequence = KeySequence(keys: text) else {
                    mistakes.append((place, "\"\(text)\" is not a key. Examples: \"j\", \"G\", \"g g\", \"cmd+shift+t\", \"space\""))
                    continue
                }
                if let other = used.first(where: { $0.0.collides(with: sequence) }) {
                    mistakes.append((place, "\"\(text)\" is already used by \"\(other.1.rawValue)\""))
                    continue
                }
                used.append((sequence, command))
                sequences.append(sequence)
            }
            keys[command] = sequences
        }
    }
}
