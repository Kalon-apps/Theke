/// What stands where in the settings window, and in which words. The rows themselves are in SettingsTable.swift.
public struct SettingsPage: Sendable {
    public struct Item: Sendable {
        public let row: SettingRow
        public let title: String
        public var help = ""
        /// Waits behind "more" while it has its usual value.
        public var isRare = false
        /// Values in words. Without one the value is shown as it is in the file.
        public var names: [String: String] = [:]
        /// Why it does nothing at the moment.
        public var waits: @Sendable (Settings) -> String? = { _ in nil }
        /// Other words people look for.
        public var words = ""

        public func name(of value: String) -> String { names[value] ?? value.prefix(1).uppercased() + value.dropFirst().replacingOccurrences(of: "_", with: " ") }
    }
    public struct Group: Sendable { public let title: String; public var items: [Item] }

    public let id: String, title: String, symbol: String, about: String
    /// Sections of config.toml. A row that no page names is shown at the end of the page of its section.
    let sections: [String]
    public internal(set) var groups: [Group]

    /// Made when the settings window opens, and gone with it.
    public static func all() -> [SettingsPage] {
        var pages = [look, colours, files, sides, behaviour, keyboard]
        let named = Set(pages.flatMap { $0.groups.flatMap { $0.items.map(\.row.key) } })
        for row in SettingRow.all where !named.contains(row.key) {
            let page = pages.firstIndex { $0.sections.contains(row.section) } ?? 4
            let words = row.name.replacingOccurrences(of: "_", with: " ")
            let item = Item(row: row, title: words.prefix(1).uppercased() + words.dropFirst(), help: row.help.prefix(1).uppercased() + row.help.dropFirst(), isRare: true)
            if pages[page].groups.last?.title == "Also" { pages[page].groups[pages[page].groups.count - 1].items.append(item) } else { pages[page].groups.append(Group(title: "Also", items: [item])) }
        }
        return pages
    }

    private static func item(_ key: String, _ title: String, _ help: String = "", isRare: Bool = false, names: [String: String] = [:], words: String = "",
                             waits: @escaping @Sendable (Settings) -> String? = { _ in nil }) -> Item {
        Item(row: SettingRow.all.first { $0.key == key }!, title: title, help: help, isRare: isRare, names: names, waits: waits, words: words)
    }
    /// The reason, unless something is so.
    private static func unless(_ isSo: @escaping @Sendable (Settings) -> Bool, _ why: String) -> @Sendable (Settings) -> String? { { isSo($0) ? nil : why } }

    private static var look: SettingsPage {
        SettingsPage(id: "look", title: "Look", symbol: "paintbrush", about: "Text, corners and the parts of the window.", sections: ["look"], groups: [
            Group(title: "Text", items: [
                item("look.font", "Font", names: ["": "Font of macOS"], words: "typeface family letters"),
                item("look.font_size", "Size", words: "text letters bigger smaller"),
                item("look.mono_font", "Font in previews of texts", isRare: true, names: ["": "Font of macOS"], words: "mono code"),
            ]),
            Group(title: "Shape", items: [
                item("look.corner_radius", "Rounded corners", "0 is square.", words: "radius roundness"),
                item("look.spacing", "Space around the files", words: "gap margin padding"),
                item("look.transparency", "Transparency", "What is behind shines softly through the window. The files stay on solid ground.", words: "blur glass opacity see through"),
            ]),
            Group(title: "Parts of the window", items: [
                item("look.tabs_always", "Row of tabs", "Also when there is only one tab.", words: "tab bar"),
                item("look.status_line", "Line at the bottom", "How many files there are, and how much room is left.", words: "status bar"),
                item("look.path_in_full", "Whole path at the top", "From the disk on, not from Home.", words: "breadcrumbs"),
                item("look.motion", "Soft appearance", "Questions and lists fade in for a moment.", words: "animation reduce motion"),
            ]),
        ])
    }

    private static var colours: SettingsPage {
        SettingsPage(id: "colours", title: "Colours", symbol: "swatchpalette", about: "One palette for light and dark, and your own accent.", sections: [], groups: [
            Group(title: "", items: [
                item("look.palette", "Palette", names: ["auto": "Like Kalon", Product.command: Product.name], words: "theme palette kalon wallpaper colours \(PalettePair.names.joined(separator: " "))"),
                item("look.appearance", "Light or dark", names: ["auto": "By itself"], words: "theme appearance night mode"),
                item("look.accent", "Accent", "Where you are, folders and what is selected.", names: ["": "Its own"], words: "highlight colour"),
            ]),
        ])
    }

    private static var files: SettingsPage {
        func width(_ column: Settings.Column) -> Item {
            item("list.\(column.rawValue)_width", "Width of “\(column.title)”", isRare: true, words: "column", waits: unless({ $0.columns.contains(column) }, "“\(column.title)” is not shown."))
        }
        return SettingsPage(id: "files", title: "Files", symbol: "list.bullet", about: "How folders are shown.", sections: ["list", "grid", "columns"], groups: [
            Group(title: "Order", items: [
                item("list.view", "Folders open as", words: "view standard"),
                item("list.sort", "Sorted by", names: ["changed": "Date changed", "created": "Date created", "added": "Date added"], words: "order"),
                item("list.folders_first", "Folders before files"),
                item("list.group", "Headings", names: ["changed": "Date changed"], words: "groups sections"),
                item("list.show_hidden", "Hidden files", "Those whose name begins with a dot, and others that macOS hides.", words: "dot invisible"),
                item("list.remember_per_folder", "Each folder keeps its view", "The view, order and groups chosen in it.", words: "remember per folder sort"),
                item("list.reverse", "The other way round", isRare: true, words: "reverse descending"),
                item("list.hidden_last", "Hidden files at the end", isRare: true),
            ]),
            Group(title: "Rows", items: [
                item("list.row_height", "Height of a row", words: "density compact space"),
                item("list.icon_size", "Size of the icons"),
                item("look.icons", "Icons", names: ["simple": "In your colours", "system": "From macOS"]),
                item("list.pictures", "Small pictures", "Of images, films and PDFs, instead of their icons.", words: "thumbnails previews"),
                item("list.long_names", "Long names are cut", isRare: true, names: ["middle": "In the middle", "end": "At the end"]),
            ]),
            Group(title: "Beside the name", items: [
                item("list.columns", "Shown", "Drag a heading in the list to change the order.", words: "columns details items owner permissions tags"),
                item("list.dates", "Dates", names: ["friendly": "Yesterday", "iso": "2026-12-03", "relative": "3 weeks ago"], words: "time"),
                item("list.clock", "Time", isRare: true, names: ["24h": "19:34", "12h": "7:34 pm"], words: "clock hours", waits: unless({ $0.dates != .relative }, "Dates are shown without a time.")),
                item("list.sizes", "Sizes", isRare: true, names: ["decimal": "1 MB is 1000 KB", "binary": "1 MiB is 1024 KiB"], words: "units"),
            ] + Settings.Column.allCases.map(width)),
            Group(title: "Grid", items: [
                item("grid.size", "Size of the pictures", "“Bigger” and “Smaller” change it, too.", words: "thumbnails icons zoom"),
            ]),
            Group(title: "Folders side by side", items: [
                item("columns.width", "Width of a column", "About this wide; they fill the window.", words: "miller"),
                item("columns.row_height", "Height of a row", isRare: true, words: "miller density"),
                item("columns.show_parents", "Begin with the folders above", isRare: true, words: "miller"),
            ]),
        ])
    }

    private static var sides: SettingsPage {
        let sidebar = unless({ $0.sidebar }, "The sidebar is switched off."), preview = unless({ $0.preview }, "The preview is switched off.")
        return SettingsPage(id: "sides", title: "Sidebar and preview", symbol: "sidebar.left", about: "What stands beside the files.", sections: ["sidebar", "preview"], groups: [
            Group(title: "Sidebar", items: [
                item("sidebar.show", "Show the sidebar"),
                item("sidebar.places", "Places", "In the order in which you switch them on.", names: ["icloud": "iCloud Drive"], words: "favourites folders cloud", waits: sidebar),
                item("sidebar.disks", "Disks", words: "drives volumes", waits: sidebar),
                item("sidebar.width", "Width of the sidebar", isRare: true, waits: sidebar),
                item("sidebar.disk_images", "Mounted disk images", "Such as installers.", isRare: true, names: ["folded": "In one row"], waits: unless({ $0.sidebar && $0.disks }, "Disks are not shown.")),
            ]),
            Group(title: "Preview", items: [
                item("preview.show", "Show the preview", "When the window is wide enough.", words: "inspector"),
                item("preview.side", "Side", names: ["right": "At the right", "left": "At the left"], waits: preview),
                item("preview.pictures", "Pictures of files", words: "thumbnails images", waits: preview),
                item("preview.text", "Beginning of texts", waits: preview),
                item("preview.width", "Width of the preview", isRare: true, waits: preview),
            ]),
        ])
    }

    private static var behaviour: SettingsPage {
        let changes = unless({ $0.fileChanges }, Settings.whyOff + ".")
        return SettingsPage(id: "behaviour", title: "Behaviour", symbol: "cursorarrow.click", about: "What a click and a key do.", sections: ["general", "search"], groups: [
            Group(title: "Opening", items: [
                item("general.start_in", "A new window begins in", names: ["home": "Home", "last": "The last tabs"], words: "start folder"),
                item("general.single_click", "Open with one click", "Instead of two."),
                item("general.double_click", "A double click on a folder", names: ["here": "Opens it here", "tab": "Opens a new tab"], waits: unless({ !$0.singleClick }, "One click opens it already.")),
                item("general.return_key", "Return", names: ["open": "Opens", "rename": "Changes the name"], words: "enter rename finder", waits: changes),
                item("general.new_tab_in_front", "Go to a new tab at once", isRare: true),
            ]),
            Group(title: "Finding", items: [
                item("general.typing", "Typing a name", names: ["filter": "Shows what fits here", "search": "Searches below too", "jump": "Goes to the name"], words: "find filter search letters",
                     waits: unless({ $0.keyStyle == .normal }, "With Vim keys letters are commands.")),
                item("search.limit", "A search stops after", "So many finds.", isRare: true),
            ]),
            Group(title: "Changing files", items: [
                item("general.file_changes", "\(Product.name) may change files", "Everything but deleting for good can be undone. \(Settings.whyOff), so this is off at first.", words: "read only write trash copy move rename delete"),
                item("general.ask_before_trash", "Ask before the Trash", words: "confirm delete", waits: changes),
            ]),
            Group(title: "Terminal", items: [
                item("general.terminal", "Program", "For “Terminal here”.", words: "shell console", waits: unless({ $0.terminalCommand.isEmpty }, "The command below is used instead.")),
                item("general.terminal_command", "Command", "For terminals that need one, with {folder} where the folder belongs.", isRare: true, words: "shell console kitty"),
            ]),
        ])
    }

    private static var keyboard: SettingsPage {
        SettingsPage(id: "keyboard", title: "Keyboard", symbol: "keyboard", about: "Every command and its keys.", sections: [], groups: [
            Group(title: "", items: [
                item("general.keys", "Letters", "Type a name, or are commands as in Vim.", names: ["normal": "Type a name", "vim": "Vim"], words: "keys shortcuts normal"),
            ]),
        ])
    }
}
