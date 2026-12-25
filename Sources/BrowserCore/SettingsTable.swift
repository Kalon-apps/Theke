import Foundation

/// One line of config.toml: where it stands, what it may be, how it is read and written.
/// The program, the starting file and docs/settings.md all use this table.
public struct SettingRow: Sendable {
    public let section: String
    public let name: String
    /// Completes "must be …".
    public let accepts: String
    public let help: String
    /// false if the value doesn't fit.
    let read: @Sendable (TOMLValue, inout Settings) -> Bool
    /// The value as it would be written in the file.
    public let write: @Sendable (Settings) -> String
    /// How the settings window lets one change it.
    public enum Control: Equatable, Sendable {
        case flag, number(ClosedRange<Double>), text
        case choice([String])
        /// Several texts, some of them known.
        case list([String])
    }
    public var control = Control.text

    public static let sections = ["general", "look", "list", "grid", "columns", "sidebar", "preview", "search"]
    public static let sectionHelp = [
        "general": "General behavior", "look": "Appearance", "list": "List view", "grid": "Grid view", "columns": "Column view",
        "sidebar": "Sidebar", "preview": "Preview", "search": "Search",
    ]

    public static let all: [SettingRow] = [
        text("general", "start_in", \.startIn, accepts: "\"home\", \"last\" or a folder", "what new windows open; \"last\" restores the tabs of the last window") {
            $0 == "home" || $0 == "last" || $0.hasPrefix("/") || $0 == "~" || $0.hasPrefix("~/")
        },
        choice("general", "keys", \.keyStyle, "shortcut style; normal: typing letters finds files; vim: letters are commands, as in Vim"),
        choice("general", "typing", \.typing, "what typing letters does with keys = \"normal\": filter this folder, search its subfolders, or jump to the first name that starts with them"),
        flag("general", "single_click", \.singleClick, "open with a single click instead of a double-click"),
        choice("general", "double_click", \.doubleClick, "a double-click opens a folder here or in a new tab"),
        choice("general", "return_key", \.returnKey, "what Return does: open the file, or rename it as in Finder (needs file_changes)"),
        flag("general", "file_changes", \.fileChanges, "allow file changes: copy, move, rename, Trash, undo; when off, files are read-only"),
        flag("general", "ask_before_trash", \.askBeforeTrash, "ask before moving items to the Trash"),
        flag("general", "recent_places", \.recentPlaces, "remember recent folders and files; turning it off also clears them"),
        flag("general", "new_tab_in_front", \.newTabInFront, "switch to new tabs when they open"),
        text("general", "terminal", \.terminal, accepts: "the name of an app", "the app used by \"Open in Terminal\"") { !$0.isEmpty },
        list("general", "terminal_command", \.terminalCommand, accepts: "a list of words",
             "custom command for terminals that need one, such as [\"/opt/homebrew/bin/kitty\", \"--directory\", \"{folder}\"]; used instead of terminal"),

        choice("look", "appearance", \.appearance, "light or dark; auto follows macOS"),
        text("look", "palette", \.palette, accepts: "\"auto\", \"\(Product.command)\" or the name of a theme",
             "color theme; auto: the colors of Kalon if it is installed, otherwise those of \(Product.name); or \(PalettePair.names.map(quoted).joined(separator: ", ")); or the name of a file in the folder palettes next to config.toml, without .json") {
            !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("/")
        },
        text("look", "accent", \.accent, accepts: "a color such as \"#8fb8a8\"", "accent color, also for folders and the selection; empty uses the one of the theme") { $0.isEmpty || RGBA(hex: $0) != nil },
        text("look", "font", \.font, accepts: "the name of a font", "empty uses the system font") { _ in true },
        number("look", "font_size", \.fontSize, 9...24, "font size in points"),
        text("look", "mono_font", \.monoFont, accepts: "the name of a font", "monospaced font for text previews; empty uses the one of macOS") { _ in true },
        choice("look", "icons", \.icons, "simple: icons in the theme colors; system: the icons of macOS"),
        number("look", "corner_radius", \.cornerRadius, 0...24, "corner radius of the panels; 0 is square"),
        number("look", "spacing", \.spacing, 0...24, "space around the files, in points"),
        number("look", "transparency", \.transparency, 0...60, "transparency of the window around the files, in percent"),
        flag("look", "tabs_always", \.tabsAlways, "show the tab bar even with one tab"),
        flag("look", "status_line", \.statusLine, "show the status bar"),
        flag("look", "path_in_full", \.pathInFull, "show the full path from the disk instead of from Home"),
        flag("look", "motion", \.motion, "animations: dialogs and lists fade in briefly; always off when macOS is set to reduce motion"),

        choice("list", "view", \.view, "default view"),
        number("list", "row_height", \.rowHeight, 18...80, "row height in points"),
        number("list", "icon_size", \.iconSize, 10...64, "icon size in points"),
        SettingRow(section: "list", name: "columns", accepts: "a list out of " + Settings.Column.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", "),
                   help: "visible columns, in this order", read: { value, settings in
                       guard let columns = value.array?.map({ $0.string.flatMap(Settings.Column.init(rawValue:)) }), !columns.contains(nil),
                             Set(columns).count == columns.count else { return false }
                       settings.columns = columns.compactMap { $0 }
                       return true
                   }, write: { write($0.columns.map(\.rawValue)) }, control: .list(Settings.Column.allCases.map(\.rawValue))),
        width(.kind), width(.size), width(.changed), width(.created), width(.added), width(.items), width(.tags), width(.permissions), width(.owner),
        choice("list", "sort", \.sortBy, "sort by"),
        flag("list", "reverse", \.sortReversed, "reverse the sort order"),
        choice("list", "group", \.group, "group items in list and grid view by kind, date modified or size"),
        flag("list", "folders_first", \.foldersFirst, "show folders first"),
        flag("list", "hidden_last", \.hiddenLast, "show hidden files last"),
        flag("list", "show_hidden", \.showHidden, "show hidden files"),
        flag("list", "remember_per_folder", \.rememberPerFolder, "remember view, sort order and groups for each folder"),
        choice("list", "long_names", \.longNames, "where long names are truncated"),
        choice("list", "dates", \.dates, "date format: \"Yesterday 19:34\", \"2026-12-03 19:34\" or \"3 weeks ago\""),
        choice("list", "clock", \.clock, "time format: \"19:34\" or \"7:34 pm\""),
        choice("list", "sizes", \.sizes, "size units: 1 MB is 1000 KB, as in macOS, or 1 MiB is 1024 KiB"),
        flag("list", "pictures", \.listPictures, "show thumbnails of images, movies and PDFs instead of icons"),

        number("grid", "size", \.gridSize, 32...256, "thumbnail size in points; \"Zoom In\" and \"Zoom Out\" change it"),

        number("columns", "width", \.millerWidth, 120...800, "column width in points; approximate, because the columns fill the window"),
        number("columns", "row_height", \.millerRowHeight, 18...80, "row height in points"),
        flag("columns", "show_parents", \.millerParents, "also show the parent folders"),

        flag("sidebar", "show", \.sidebar, "show the sidebar"),
        number("sidebar", "width", \.sidebarWidth, 140...400, "sidebar width in points"),
        list("sidebar", "places", \.places, accepts: "a list of folders",
             known: ["home", "desktop", "documents", "downloads", "pictures", "music", "movies", "applications", "icloud", "trash"],
             "\"home\", \"desktop\", \"documents\", \"downloads\", \"pictures\", \"music\", \"movies\", \"applications\", \"icloud\", \"trash\" or any folder path"),
        flag("sidebar", "disks", \.disks, "show the disks"),
        choice("sidebar", "disk_images", \.diskImages, "mounted disk images, such as installers: several folded into one row, all of them, or none"),

        flag("preview", "show", \.preview, "show the preview when the window is wide enough"),
        number("preview", "width", \.previewWidth, 200...800, "preview width in points"),
        choice("preview", "side", \.previewSide, "position beside the files"),
        flag("preview", "text", \.previewText, "show the contents of text files"),
        flag("preview", "pictures", \.previewPictures, "show thumbnails"),

        number("search", "limit", \.searchLimit, 100...100_000, "maximum number of search results"),
    ]

    // MARK: Kinds of rows

    private typealias Field<T> = WritableKeyPath<Settings, T> & Sendable

    private static func flag(_ section: String, _ name: String, _ field: Field<Bool>, _ help: String) -> SettingRow {
        SettingRow(section: section, name: name, accepts: "true or false", help: help, read: { value, settings in
            guard let on = value.bool else { return false }
            settings[keyPath: field] = on
            return true
        }, write: { $0[keyPath: field] ? "true" : "false" }, control: .flag)
    }

    private static func number(_ section: String, _ name: String, _ field: Field<Double>, _ range: ClosedRange<Double>, _ help: String) -> SettingRow {
        SettingRow(section: section, name: name, accepts: "a number from \(plain(range.lowerBound)) to \(plain(range.upperBound))", help: help, read: { value, settings in
            guard let number = value.double, range.contains(number) else { return false }
            settings[keyPath: field] = number
            return true
        }, write: { plain($0[keyPath: field]) }, control: .number(range))
    }

    private static func choice<T: RawRepresentable & CaseIterable>(_ section: String, _ name: String, _ field: Field<T>, _ help: String) -> SettingRow
    where T.RawValue == String {
        SettingRow(section: section, name: name, accepts: T.allCases.map { quoted($0.rawValue) }.joined(separator: " or "), help: help, read: { value, settings in
            guard let one = value.string.flatMap(T.init(rawValue:)) else { return false }
            settings[keyPath: field] = one
            return true
        }, write: { quoted($0[keyPath: field].rawValue) }, control: .choice(T.allCases.map(\.rawValue)))
    }

    private static func text(_ section: String, _ name: String, _ field: Field<String>, accepts: String, _ help: String,
                             fits: @escaping @Sendable (String) -> Bool) -> SettingRow {
        SettingRow(section: section, name: name, accepts: accepts, help: help, read: { value, settings in
            guard let text = value.string, fits(text) else { return false }
            settings[keyPath: field] = text
            return true
        }, write: { quoted($0[keyPath: field]) })
    }

    private static func list(_ section: String, _ name: String, _ field: Field<[String]>, accepts: String, known: [String] = [], _ help: String) -> SettingRow {
        SettingRow(section: section, name: name, accepts: accepts, help: help, read: { value, settings in
            guard let all = value.array else { return false }
            let texts = all.compactMap(\.string)
            guard texts.count == all.count else { return false }
            settings[keyPath: field] = texts
            return true
        }, write: { write($0[keyPath: field]) }, control: .list(known))
    }

    private static func width(_ column: Settings.Column) -> SettingRow {
        SettingRow(section: "list", name: column.rawValue + "_width", accepts: "a number from 40 to 600", help: "width of the column \(column.title), in points", read: { value, settings in
            guard let number = value.double, (40...600).contains(number) else { return false }
            settings.widths[column] = number
            return true
        }, write: { plain($0.widths[column] ?? 100) }, control: .number(40...600))
    }

    // MARK: One value

    public var key: String { section + "." + name }
    private static func parse(_ written: String) -> TOMLValue? { try? TOMLParser.parse("x = " + written).values["x"] }
    /// Takes a value as it is written in the file. false if it doesn't fit.
    public func take(_ written: String, into settings: inout Settings) -> Bool { SettingRow.parse(written).map { read($0, &settings) } ?? false }
    public func isUsual(_ settings: Settings) -> Bool { write(settings) == write(Settings()) }
    /// A text, or the texts of a list, without the signs around them; a number or a flag as it is written.
    public func texts(_ settings: Settings) -> [String] {
        let written = write(settings), value = SettingRow.parse(written)
        return value?.string.map { [$0] } ?? value?.array?.compactMap(\.string) ?? [written]
    }

    public static func plain(_ n: Double) -> String { n == n.rounded() ? String(Int(n)) : String(n) }
    public static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "\\n") + "\""
    }
    public static func write(_ texts: [String]) -> String { "[" + texts.map(quoted).joined(separator: ", ") + "]" }
}
