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
        "general": "How the program behaves", "look": "How it looks", "list": "The list of files", "grid": "The grid of pictures", "columns": "Folders side by side",
        "sidebar": "Places at the left", "preview": "The preview beside the files", "search": "Finding names below a folder",
    ]

    public static let all: [SettingRow] = [
        text("general", "start_in", \.startIn, accepts: "\"home\", \"last\" or a folder", "where a new window begins; \"last\" opens the tabs of the last window again") {
            $0 == "home" || $0 == "last" || $0.hasPrefix("/") || $0 == "~" || $0.hasPrefix("~/")
        },
        choice("general", "keys", \.keyStyle, "normal: letters type a name, everything else is done with arrows and Cmd; vim: letters are keys as well, as in Vim"),
        choice("general", "typing", \.typing, "with normal keys, what typing a name does: filter this folder, search below it, or jump to the first name that begins so"),
        flag("general", "single_click", \.singleClick, "open with one click instead of two"),
        choice("general", "double_click", \.doubleClick, "where a double click opens a folder: here or in a new tab"),
        choice("general", "return_key", \.returnKey, "what Return does with a file: open it, or change its name as in the Finder; that needs file_changes"),
        flag("general", "file_changes", \.fileChanges, "let the program change files: copy, move, rename, Trash, undo; when off it can only show them"),
        flag("general", "ask_before_trash", \.askBeforeTrash, "ask before something goes to the Trash"),
        flag("general", "recent_places", \.recentPlaces, "keep the folders you have been in, for \"Recent places\"; off also forgets them"),
        flag("general", "new_tab_in_front", \.newTabInFront, "go to a folder that is opened in a new tab"),
        text("general", "terminal", \.terminal, accepts: "the name of a program", "the terminal for \"Terminal here\", by its name") { !$0.isEmpty },
        list("general", "terminal_command", \.terminalCommand, accepts: "a list of words",
             "for terminals that need a command, such as [\"/opt/homebrew/bin/kitty\", \"--directory\", \"{folder}\"]; wins over terminal"),

        choice("look", "appearance", \.appearance, "auto follows macOS"),
        text("look", "palette", \.palette, accepts: "\"auto\", \"\(Product.command)\" or the name of a palette",
             "auto: the colours of Kalon if it is there, or else \(Product.name)'s own; or \(PalettePair.names.map(quoted).joined(separator: ", ")); or the name of a file in palettes beside config.toml, without .json") {
            !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("/")
        },
        text("look", "accent", \.accent, accepts: "a colour such as \"#8fb8a8\"", "another accent for any palette, also for folders and what is selected; empty means its own") { $0.isEmpty || RGBA(hex: $0) != nil },
        text("look", "font", \.font, accepts: "the name of a font", "empty means the font of macOS") { _ in true },
        number("look", "font_size", \.fontSize, 9...24, "in points"),
        text("look", "mono_font", \.monoFont, accepts: "the name of a font", "for the preview of texts; empty means the one of macOS") { _ in true },
        choice("look", "icons", \.icons, "simple icons in your colours, or the icons of macOS"),
        number("look", "corner_radius", \.cornerRadius, 0...24, "how round the panels are; 0 is square"),
        number("look", "spacing", \.spacing, 0...24, "the space around the panel with the files, in points"),
        number("look", "transparency", \.transparency, 0...60, "how much of what is behind shines through the window around the files, in percent"),
        flag("look", "tabs_always", \.tabsAlways, "show the row of tabs even with one tab"),
        flag("look", "status_line", \.statusLine, "show the line at the bottom"),
        flag("look", "path_in_full", \.pathInFull, "show the whole path from the disk on, not from Home"),
        flag("look", "motion", \.motion, "questions and lists fade in, for an eighth of a second; never when macOS is set to reduce motion"),

        choice("list", "view", \.view, "how a new window shows folders"),
        number("list", "row_height", \.rowHeight, 18...80, "in points"),
        number("list", "icon_size", \.iconSize, 10...64, "in points"),
        SettingRow(section: "list", name: "columns", accepts: "a list out of " + Settings.Column.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", "),
                   help: "what stands beside the name, in this order", read: { value, settings in
                       guard let columns = value.array?.map({ $0.string.flatMap(Settings.Column.init(rawValue:)) }), !columns.contains(nil),
                             Set(columns).count == columns.count else { return false }
                       settings.columns = columns.compactMap { $0 }
                       return true
                   }, write: { write($0.columns.map(\.rawValue)) }, control: .list(Settings.Column.allCases.map(\.rawValue))),
        width(.kind), width(.size), width(.changed), width(.created), width(.added), width(.items), width(.tags), width(.permissions), width(.owner),
        choice("list", "sort", \.sortBy, "the usual order"),
        flag("list", "reverse", \.sortReversed, "turn the order around"),
        choice("list", "group", \.group, "headings in list and grid: by kind, by date changed or by size"),
        flag("list", "folders_first", \.foldersFirst, "folders before files"),
        flag("list", "hidden_last", \.hiddenLast, "hidden files after all others"),
        flag("list", "show_hidden", \.showHidden, "show hidden files"),
        flag("list", "remember_per_folder", \.rememberPerFolder, "each folder keeps the view, order and grouping chosen in it"),
        choice("list", "long_names", \.longNames, "where a name that is too long is cut"),
        choice("list", "dates", \.dates, "\"Yesterday 19:34\", \"2026-12-03 19:34\" or \"3 weeks ago\""),
        choice("list", "clock", \.clock, "\"19:34\" or \"7:34 pm\""),
        choice("list", "sizes", \.sizes, "1 MB as 1000 KB, as macOS counts, or 1 MiB as 1024 KiB"),
        flag("list", "pictures", \.listPictures, "show small pictures of images, films and PDFs instead of their icons"),

        number("grid", "size", \.gridSize, 32...256, "of the pictures, in points; \"Bigger\" and \"Smaller\" change it"),

        number("columns", "width", \.millerWidth, 120...800, "of each column, in points; they are made to fill the window, so it is about this"),
        number("columns", "row_height", \.millerRowHeight, 18...80, "in points"),
        flag("columns", "show_parents", \.millerParents, "begin with the folders above the one you are in"),

        flag("sidebar", "show", \.sidebar, "show the sidebar"),
        number("sidebar", "width", \.sidebarWidth, 140...400, "in points"),
        list("sidebar", "places", \.places, accepts: "a list of folders",
             known: ["home", "desktop", "documents", "downloads", "pictures", "music", "movies", "applications", "icloud", "trash"],
             "\"home\", \"desktop\", \"documents\", \"downloads\", \"pictures\", \"music\", \"movies\", \"applications\", \"icloud\", \"trash\" or any path"),
        flag("sidebar", "disks", \.disks, "show the disks"),
        choice("sidebar", "disk_images", \.diskImages, "mounted disk images such as installers: several folded into one row, all of them, or none"),

        flag("preview", "show", \.preview, "show the preview when there is room"),
        number("preview", "width", \.previewWidth, 200...800, "in points"),
        choice("preview", "side", \.previewSide, "of the files on which it stands"),
        flag("preview", "text", \.previewText, "show the beginning of texts"),
        flag("preview", "pictures", \.previewPictures, "show small pictures of files"),

        number("search", "limit", \.searchLimit, 100...100_000, "a search stops after this many finds"),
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
        SettingRow(section: "list", name: column.rawValue + "_width", accepts: "a number from 40 to 600", help: "of the column, in points", read: { value, settings in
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
