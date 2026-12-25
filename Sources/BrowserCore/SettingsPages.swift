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
        /// What it was called before; a search still finds it.
        public var former = ""

        public func name(of value: String) -> String { names[value] ?? value.prefix(1).uppercased() + value.dropFirst().replacingOccurrences(of: "_", with: " ") }
    }
    public struct Group: Sendable { public let title: String; public var former = ""; public var items: [Item] }

    public let id: String, title: String, symbol: String, about: String
    /// What the page was called before; a search still finds it.
    public let former: String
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
            if pages[page].groups.last?.title == "Other" { pages[page].groups[pages[page].groups.count - 1].items.append(item) } else { pages[page].groups.append(Group(title: "Other", items: [item])) }
        }
        return pages
    }

    private static func item(_ key: String, _ title: String, _ help: String = "", former: String = "", isRare: Bool = false, names: [String: String] = [:], words: String = "",
                             waits: @escaping @Sendable (Settings) -> String? = { _ in nil }) -> Item {
        Item(row: SettingRow.all.first { $0.key == key }!, title: title, help: help, isRare: isRare, names: names, waits: waits, words: words, former: former)
    }
    /// The reason, unless something is so.
    private static func unless(_ isSo: @escaping @Sendable (Settings) -> Bool, _ why: String) -> @Sendable (Settings) -> String? { { isSo($0) ? nil : why } }

    private static var look: SettingsPage {
        SettingsPage(id: "look", title: "Interface", symbol: "paintbrush", about: "Text, shape and parts of the window.", former: "Look", sections: ["look"], groups: [
            Group(title: "Text", items: [
                item("look.font", "Font", names: ["": "System Font"], words: "typeface family letters"),
                item("look.font_size", "Font Size", former: "Size", words: "text letters bigger smaller"),
                item("look.mono_font", "Monospaced Font", "For text previews.", former: "Font in previews of texts", isRare: true, names: ["": "System Font"], words: "mono code"),
            ]),
            Group(title: "Shape", items: [
                item("look.corner_radius", "Corner Radius", "0 is square.", former: "Rounded corners", words: "radius roundness"),
                item("look.spacing", "Spacing", "The space around the files.", former: "Space around the files", words: "gap margin padding"),
                item("look.transparency", "Transparency", "What is behind the window shines through its edges. The files keep a solid background.", words: "blur glass opacity see through"),
            ]),
            Group(title: "Window", former: "Parts of the window", items: [
                item("look.tabs_always", "Tab Bar", "Show it even with one tab.", former: "Row of tabs", words: "tab bar"),
                item("look.status_line", "Status Bar", "Number of items and available space.", former: "Line at the bottom", words: "status bar"),
                item("look.path_in_full", "Show Full Path", "From the disk instead of from Home.", former: "Whole path at the top", words: "breadcrumbs"),
                item("look.motion", "Animations", "Dialogs and lists fade in briefly.", former: "Soft appearance", words: "motion reduce fade"),
            ]),
        ])
    }

    private static var colours: SettingsPage {
        SettingsPage(id: "colors", title: "Colors", symbol: "swatchpalette", about: "Color theme for light and dark, and your accent color.", former: "Colours", sections: [], groups: [
            Group(title: "", items: [
                item("look.palette", "Color Theme", former: "Palette", names: ["auto": "Same as Kalon", Product.command: Product.name], words: "theme palette kalon wallpaper colours scheme \(PalettePair.names.joined(separator: " "))"),
                item("look.appearance", "Appearance", former: "Light or dark", names: ["auto": "Auto"], words: "theme night mode system automatic"),
                item("look.accent", "Accent Color", "For folders, the selection and the current location.", former: "Accent", names: ["": "From theme"], words: "highlight colour color"),
            ]),
        ])
    }

    private static var files: SettingsPage {
        func width(_ column: Settings.Column) -> Item {
            item("list.\(column.rawValue)_width", "Column Width: \(column.title)", former: "Width of", isRare: true, words: "column", waits: unless({ $0.columns.contains(column) }, "“\(column.title)” is not shown."))
        }
        return SettingsPage(id: "files", title: "Files", symbol: "list.bullet", about: "How folders are shown.", former: "", sections: ["list", "grid", "columns"], groups: [
            Group(title: "View & Sorting", former: "Order", items: [
                item("list.view", "Default View", former: "Folders open as", words: "view standard"),
                item("list.sort", "Sort By", former: "Sorted by", names: ["changed": "Date Modified", "created": "Date Created", "added": "Date Added"], words: "order"),
                item("list.folders_first", "Folders First", former: "Folders before files"),
                item("list.group", "Group By", former: "Headings", names: ["changed": "Date Modified"], words: "groups sections grouping"),
                item("list.show_hidden", "Show Hidden Files", "Files whose name begins with a dot, and others that macOS hides.", former: "Hidden files", words: "dot invisible"),
                item("list.remember_per_folder", "Remember View for Each Folder", "View, sort order and groups.", former: "Each folder keeps its view", words: "remember per folder sort"),
                item("list.reverse", "Reverse Sort Order", former: "The other way round", isRare: true, words: "reverse descending"),
                item("list.hidden_last", "Hidden Files Last", former: "Hidden files at the end", isRare: true),
            ]),
            Group(title: "List", former: "Rows", items: [
                item("list.row_height", "Row Height", former: "Height of a row", words: "density compact space"),
                item("list.icon_size", "Icon Size", former: "Size of the icons"),
                item("look.icons", "Icon Style", former: "Icons", names: ["simple": "Themed", "system": "macOS"]),
                item("list.pictures", "Show Thumbnails", "For images, movies and PDFs, instead of icons.", former: "Small pictures", words: "thumbnails previews"),
                item("list.long_names", "Truncate Long Names", former: "Long names are cut", isRare: true, names: ["middle": "Middle", "end": "End"]),
            ]),
            Group(title: "Columns", former: "Beside the name", items: [
                item("list.columns", "Visible Columns", "Drag a column header in the list to change the order.", former: "Shown", words: "columns details items owner permissions tags"),
                item("list.dates", "Date Format", former: "Dates", names: ["friendly": "Yesterday", "iso": "2026-12-03", "relative": "3 weeks ago"], words: "time"),
                item("list.clock", "Time Format", former: "Time", isRare: true, names: ["24h": "19:34", "12h": "7:34 pm"], words: "clock hours", waits: unless({ $0.dates != .relative }, "The date format shows no time.")),
                item("list.sizes", "Size Units", former: "Sizes", isRare: true, names: ["decimal": "1 MB is 1000 KB", "binary": "1 MiB is 1024 KiB"], words: "units"),
            ] + Settings.Column.allCases.map(width)),
            Group(title: "Grid", items: [
                item("grid.size", "Thumbnail Size", "“Zoom In” and “Zoom Out” change it, too.", former: "Size of the pictures", words: "thumbnails icons zoom"),
            ]),
            Group(title: "Column View", former: "Folders side by side", items: [
                item("columns.width", "Column Width", "Approximate. The columns fill the window.", former: "Width of a column", words: "miller"),
                item("columns.row_height", "Row Height", former: "Height of a row", isRare: true, words: "miller density"),
                item("columns.show_parents", "Show Parent Folders", former: "Begin with the folders above", isRare: true, words: "miller"),
            ]),
        ])
    }

    private static var sides: SettingsPage {
        let sidebar = unless({ $0.sidebar }, "The sidebar is hidden."), preview = unless({ $0.preview }, "The preview is hidden.")
        return SettingsPage(id: "sides", title: "Sidebar & Preview", symbol: "sidebar.left", about: "What is shown beside the files.", former: "Sidebar and preview", sections: ["sidebar", "preview"], groups: [
            Group(title: "Sidebar", items: [
                item("sidebar.show", "Show Sidebar", former: "Show the sidebar"),
                item("sidebar.places", "Places", "Shown in the order in which you turn them on.", names: ["icloud": "iCloud Drive"], words: "favourites folders cloud", waits: sidebar),
                item("sidebar.disks", "Show Disks", former: "Disks", words: "drives volumes", waits: sidebar),
                item("sidebar.width", "Sidebar Width", former: "Width of the sidebar", isRare: true, waits: sidebar),
                item("sidebar.disk_images", "Disk Images", "Mounted disk images, such as installers.", former: "Mounted disk images", isRare: true, names: ["folded": "Grouped"], waits: unless({ $0.sidebar && $0.disks }, "Disks are not shown.")),
            ]),
            Group(title: "Preview", items: [
                item("preview.show", "Show Preview", "When the window is wide enough.", former: "Show the preview", words: "inspector"),
                item("preview.side", "Position", former: "Side", names: ["right": "Right", "left": "Left"], waits: preview),
                item("preview.pictures", "Show Thumbnails", former: "Pictures of files", words: "thumbnails images", waits: preview),
                item("preview.text", "Show Text Contents", former: "Beginning of texts", waits: preview),
                item("preview.width", "Preview Width", former: "Width of the preview", isRare: true, waits: preview),
            ]),
        ])
    }

    private static var behaviour: SettingsPage {
        let changes = unless({ $0.fileChanges }, Settings.whyOff + ".")
        return SettingsPage(id: "behaviour", title: "General", symbol: "cursorarrow.click", about: "Opening, typing and file operations.", former: "Behaviour", sections: ["general", "search"], groups: [
            Group(title: "Opening", items: [
                item("general.start_in", "New Windows Open", former: "A new window begins in", names: ["home": "Home", "last": "Last Session"], words: "start folder"),
                item("general.single_click", "Open with Single Click", "Instead of a double-click.", former: "Open with one click"),
                item("general.double_click", "Double-Click on a Folder", former: "A double click on a folder", names: ["here": "Open Here", "tab": "Open in New Tab"], waits: unless({ !$0.singleClick }, "A single click already opens it.")),
                item("general.return_key", "Return Key", former: "Return", names: ["open": "Open", "rename": "Rename"], words: "enter rename finder", waits: changes),
                item("general.recent_places", "Remember Recent Folders and Files", "Turning it off also clears them.", former: "Recent places", isRare: true, words: "history privacy"),
                item("general.new_tab_in_front", "Switch to New Tabs", former: "Go to a new tab at once", isRare: true),
            ]),
            Group(title: "Search", former: "Finding", items: [
                item("general.typing", "When You Start Typing", former: "Typing a name", names: ["filter": "Filter Folder", "search": "Search Subfolders", "jump": "Jump to Name"], words: "find filter search letters",
                     waits: unless({ $0.keyStyle == .normal }, "With the Vim shortcut style, letters are commands.")),
                item("search.limit", "Search Result Limit", former: "A search stops after", isRare: true),
            ]),
            Group(title: "File Operations", former: "Changing files", items: [
                item("general.file_changes", "Allow File Changes", "Copy, move, rename, delete. Everything except Delete Permanently can be undone. Off by default because it is new.", former: "\(Product.name) may change files", words: "read only write trash copy move rename delete"),
                item("general.ask_before_trash", "Ask Before Moving to Trash", former: "Ask before the Trash", words: "confirm delete", waits: changes),
            ]),
            Group(title: "Terminal", items: [
                item("general.terminal", "Terminal App", "Used by “Open in Terminal”.", former: "Program", words: "shell console", waits: unless({ $0.terminalCommand.isEmpty }, "The custom command is used instead.")),
                item("general.terminal_command", "Custom Command", "For terminals that need one. {folder} stands for the folder.", former: "Command", isRare: true, words: "shell console kitty"),
            ]),
        ])
    }

    private static var keyboard: SettingsPage {
        SettingsPage(id: "keyboard", title: "Keyboard Shortcuts", symbol: "keyboard", about: "All commands and their shortcuts.", former: "Keyboard", sections: [], groups: [
            Group(title: "", items: [
                item("general.keys", "Shortcut Style", "Standard: typing letters finds files. Vim: letters are commands.", former: "Letters", names: ["normal": "Standard", "vim": "Vim"], words: "keys shortcuts normal"),
            ]),
        ])
    }
}
