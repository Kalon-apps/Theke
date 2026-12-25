/// Everything the program can do, with its usual keys. Keys, menus, buttons, the page of keys and
/// docs/keys.md all come from this list.
public enum Command: String, CaseIterable, Sendable {
    case down, up, enter_folder, parent_folder, unfold, fold, open, first, last, half_page_down, half_page_up, page_down, page_up
    case back, forward, go_home, go_desktop, go_documents, go_downloads, go_applications, go_trash, go_root, recent_places, recent_files, edit_path, connect_server, eject, refresh
    case filter, search
    case select_down, select_up, toggle_selection, select_range, select_all, invert_selection, select_pattern, clear
    case quick_preview, show_info, toggle_preview, toggle_sidebar, toggle_hidden, view_list, view_columns, view_grid, two_panes, folder_sizes, full_screen, bigger, smaller, usual_zoom
    case sort_name, sort_kind, sort_size, sort_changed, sort_created, sort_added, reverse_sort
    case group_none, group_kind, group_changed, group_size, forget_view
    case new_tab, close_tab, reopen_tab, next_tab, previous_tab, open_in_tab, open_in_background_tab, open_on_other_side, tab_to_window
    case tab_1, tab_2, tab_3, tab_4, tab_5, tab_6, tab_7, tab_8, last_tab
    case new_window, open_in_window, close_window, switch_area
    case open_with, look_inside, share, show_in_finder, show_original, open_terminal, copy_path, copy_name, pin_folder, show_menu
    case copy_files, cut_files, paste, move_here, copy_to_other, move_to_other, duplicate, make_alias, make_link, rename, rename_many, new_folder, folder_with_selection, new_file
    case compress, compress_as, extract, extract_to, edit_tags, trash, put_back, empty_trash, delete_for_good, undo, redo, stop_change, pause_change
    case command_palette, show_keys, open_settings, open_settings_file, about, quit

    /// In the list, but not built yet: nothing shows them and no key belongs to them.
    static let unfinished: Set<Command> = [
    ]
    public var isBuilt: Bool { !Command.unfinished.contains(self) }
    public static let all = allCases.filter(\.isBuilt)

    public enum Group: String, CaseIterable, Sendable {
        case moving = "Navigation", going = "Go", finding = "Search", selecting = "Selection", looking = "View", sorting = "Sort"
        case tabs = "Tabs & Windows", files = "File", changing = "Edit", program = "App"
        /// What it was called before; a search still finds it.
        public var former: String {
            switch self {
            case .moving: "Moving"
            case .going: "Going places"
            case .finding: "Finding"
            case .selecting: "Selecting"
            case .looking: "Looking"
            case .sorting: "Sorting"
            case .tabs: "Tabs and windows"
            case .files: "Files"
            case .changing: "Changing files"
            case .program: "Program"
            }
        }
    }

    /// `keys` work always, `vim` only with keys = "vim" in the settings.
    public var info: (title: String, group: Group, keys: [String], vim: [String]) {
        switch self {
        case .down: return ("Move Down", .moving, ["down"], ["j"])
        case .up: return ("Move Up", .moving, ["up"], ["k"])
        case .enter_folder: return ("Open Folder", .moving, ["right"], ["l"])
        case .parent_folder: return ("Go to Parent Folder", .moving, ["left", "cmd+up"], ["h", "backspace"])
        case .unfold: return ("Expand Folder", .moving, ["cmd+right"], ["z o"])
        case .fold: return ("Collapse Folder", .moving, ["cmd+left"], ["z x"])
        case .open: return ("Open", .moving, ["return", "cmd+down", "cmd+o"], ["o"])
        case .first: return ("Go to First Item", .moving, ["home"], ["g g"])
        case .last: return ("Go to Last Item", .moving, ["end"], ["G"])
        case .half_page_down: return ("Half Page Down", .moving, [], ["ctrl+d"])
        case .half_page_up: return ("Half Page Up", .moving, [], ["ctrl+u"])
        case .page_down: return ("Page Down", .moving, ["pagedown"], ["ctrl+f"])
        case .page_up: return ("Page Up", .moving, ["pageup"], ["ctrl+b"])

        case .back: return ("Back", .going, ["cmd+["], ["ctrl+o"])
        case .forward: return ("Forward", .going, ["cmd+]"], ["ctrl+i"])
        case .go_home: return ("Home", .going, ["cmd+shift+h"], ["g h", "~"])
        case .go_desktop: return ("Desktop", .going, ["cmd+shift+d"], ["g e"])
        case .go_documents: return ("Documents", .going, ["cmd+shift+o"], ["g o"])
        case .go_downloads: return ("Downloads", .going, ["cmd+alt+l"], ["g d"])
        case .go_applications: return ("Applications", .going, ["cmd+shift+a"], ["g a"])
        case .go_trash: return ("Trash", .going, [], ["g x"])
        case .recent_places: return ("Recent Folders", .going, ["cmd+ctrl+r"], ["g r"])
        case .recent_files: return ("Recent Files", .going, [], ["g R"])
        case .connect_server: return ("Connect to Server…", .going, ["cmd+k"], ["g s"])
        case .eject: return ("Eject", .going, ["cmd+e"], ["g E"])
        case .go_root: return ("Startup Disk", .going, ["cmd+shift+c"], ["g /"])
        case .edit_path: return ("Go to Folder…", .going, ["cmd+l", "cmd+shift+g"], [":"])
        case .refresh: return ("Refresh", .going, ["f5"], ["R"])

        case .filter: return ("Filter This Folder", .finding, ["cmd+f"], ["/"])
        case .search: return ("Search Subfolders", .finding, ["cmd+shift+f"], ["F"])

        case .select_down: return ("Extend Selection Down", .selecting, ["shift+down"], ["J"])
        case .select_up: return ("Extend Selection Up", .selecting, ["shift+up"], ["K"])
        case .toggle_selection: return ("Select or Deselect Item", .selecting, ["ctrl+space"], ["s"])
        case .select_range: return ("Selection Mode", .selecting, [], ["v"])
        case .select_all: return ("Select All", .selecting, ["cmd+a"], [])
        case .invert_selection: return ("Invert Selection", .selecting, ["cmd+shift+i"], ["*"])
        case .select_pattern: return ("Select Items Matching…", .selecting, ["cmd+s"], ["+"])
        case .clear: return ("Clear Filter and Selection", .selecting, ["escape"], [])

        case .quick_preview: return ("Quick Look", .looking, ["space", "cmd+y"], [])
        case .toggle_preview: return ("Show Preview", .looking, ["cmd+alt+p", "f8"], ["i"])
        case .show_info: return ("Get Info", .looking, ["cmd+i"], ["I"])
        case .toggle_sidebar: return ("Show Sidebar", .looking, ["cmd+b", "cmd+alt+s", "f9"], ["b"])
        case .toggle_hidden: return ("Show Hidden Files", .looking, ["cmd+shift+."], ["."])
        case .view_list: return ("View as List", .looking, ["cmd+shift+1", "cmd+alt+1"], ["z l"])
        case .view_columns: return ("View as Columns", .looking, ["cmd+shift+2", "cmd+alt+2"], ["z c"])
        case .view_grid: return ("View as Grid", .looking, ["cmd+alt+3"], ["z g"])
        case .two_panes: return ("Split View", .looking, ["f3"], ["z 2"])
        case .folder_sizes: return ("Calculate Folder Sizes", .looking, [], ["z s"])

        case .full_screen: return ("Toggle Full Screen", .looking, ["cmd+ctrl+f"], [])
        case .bigger: return ("Zoom In", .looking, ["cmd++", "cmd+="], [])
        case .smaller: return ("Zoom Out", .looking, ["cmd+-"], [])
        case .usual_zoom: return ("Actual Size", .looking, ["cmd+0"], [])

        case .sort_name: return ("Sort by Name", .sorting, [], [", n"])
        case .sort_kind: return ("Sort by Kind", .sorting, [], [", k"])
        case .sort_size: return ("Sort by Size", .sorting, [], [", s"])
        case .sort_changed: return ("Sort by Date Modified", .sorting, [], [", c"])
        case .sort_created: return ("Sort by Date Created", .sorting, [], [", b"])
        case .sort_added: return ("Sort by Date Added", .sorting, [], [", a"])
        case .reverse_sort: return ("Reverse Sort Order", .sorting, [], [", r"])
        case .group_none: return ("No Grouping", .sorting, [], [", N"])
        case .group_kind: return ("Group by Kind", .sorting, [], [", K"])
        case .group_changed: return ("Group by Date Modified", .sorting, [], [", C"])
        case .group_size: return ("Group by Size", .sorting, [], [", S"])
        case .forget_view: return ("Reset Folder View", .sorting, [], [", d"])

        case .new_tab: return ("New Tab", .tabs, ["cmd+t"], ["t"])
        case .close_tab: return ("Close Tab", .tabs, ["cmd+w"], [])
        case .reopen_tab: return ("Reopen Closed Tab", .tabs, ["cmd+shift+t"], [])
        case .next_tab: return ("Next Tab", .tabs, ["ctrl+tab", "cmd+shift+]"], ["g t"])
        case .previous_tab: return ("Previous Tab", .tabs, ["ctrl+shift+tab", "cmd+shift+["], ["g T"])
        case .open_in_tab: return ("Open in New Tab", .tabs, ["cmd+return"], ["T"])
        case .open_in_background_tab: return ("Open in Background Tab", .tabs, ["cmd+shift+return"], [])
        case .open_on_other_side: return ("Open in Other Pane", .tabs, ["cmd+alt+return"], [])
        case .tab_to_window: return ("Move Tab to New Window", .tabs, [], ["g w"])
        case .tab_1: return ("Go to Tab 1", .tabs, ["cmd+1"], [])
        case .tab_2: return ("Go to Tab 2", .tabs, ["cmd+2"], [])
        case .tab_3: return ("Go to Tab 3", .tabs, ["cmd+3"], [])
        case .tab_4: return ("Go to Tab 4", .tabs, ["cmd+4"], [])
        case .tab_5: return ("Go to Tab 5", .tabs, ["cmd+5"], [])
        case .tab_6: return ("Go to Tab 6", .tabs, ["cmd+6"], [])
        case .tab_7: return ("Go to Tab 7", .tabs, ["cmd+7"], [])
        case .tab_8: return ("Go to Tab 8", .tabs, ["cmd+8"], [])
        case .last_tab: return ("Go to Last Tab", .tabs, ["cmd+9"], [])
        case .new_window: return ("New Window", .tabs, ["cmd+n"], [])
        case .open_in_window: return ("Open in New Window", .tabs, ["shift+return"], [])
        case .close_window: return ("Close Window", .tabs, ["cmd+shift+w"], [])
        case .switch_area: return ("Switch Between Sidebar and Files", .tabs, ["tab", "shift+tab"], [])

        case .open_with: return ("Open With…", .files, [], ["O"])
        case .look_inside: return ("Show Package Contents", .files, [], ["L"])
        case .share: return ("Share…", .files, [], ["S"])
        case .show_in_finder: return ("Show in Finder", .files, ["cmd+alt+r"], ["g f"])
        case .show_original: return ("Show Original", .files, [], ["g l"])
        case .open_terminal: return ("Open in Terminal", .files, ["ctrl+`", "f4"], ["!"])
        case .copy_path: return ("Copy Path", .files, ["cmd+alt+c"], ["c p"])
        case .copy_name: return ("Copy Name", .files, [], ["c n"])
        case .pin_folder: return ("Pin to Sidebar", .files, ["cmd+ctrl+t"], ["m"])
        case .show_menu: return ("Open Context Menu", .files, ["ctrl+return"], [])

        case .copy_files: return ("Copy", .changing, ["cmd+c"], ["y"])
        case .cut_files: return ("Cut", .changing, ["cmd+x"], ["x"])
        case .paste: return ("Paste", .changing, ["cmd+v"], ["p"])
        case .move_here: return ("Move Item Here", .changing, ["cmd+alt+v"], ["P"])
        case .duplicate: return ("Duplicate", .changing, ["cmd+d"], ["c c"])
        case .copy_to_other: return ("Copy to Other Pane", .changing, ["f6"], ["c o"])
        case .move_to_other: return ("Move to Other Pane", .changing, ["shift+f6"], ["c O"])
        case .make_alias: return ("Make Alias", .changing, ["cmd+ctrl+a"], ["c l"])
        case .make_link: return ("Create Symbolic Link", .changing, [], ["c L"])
        case .rename_many: return ("Rename Multiple Items", .changing, ["cmd+shift+r", "shift+f2"], ["c r"])
        case .folder_with_selection: return ("New Folder with Selection", .changing, ["cmd+ctrl+n"], ["c a"])
        case .compress: return ("Compress", .changing, ["cmd+alt+z"], ["c z"])
        case .compress_as: return ("Compress As…", .changing, [], ["c Z"])
        case .extract: return ("Extract Here", .changing, ["cmd+alt+x"], ["c x"])
        case .extract_to: return ("Extract To…", .changing, [], ["c X"])
        case .edit_tags: return ("Edit Tags…", .changing, [], ["c t"])
        case .put_back: return ("Put Back", .changing, [], ["d p"])
        case .empty_trash: return ("Empty Trash…", .changing, ["cmd+shift+backspace"], ["d E"])
        case .rename: return ("Rename", .changing, ["cmd+r", "f2"], ["r"])
        case .new_folder: return ("New Folder", .changing, ["cmd+shift+n"], ["a"])
        case .new_file: return ("New File", .changing, ["cmd+alt+n"], ["A"])
        case .trash: return ("Move to Trash", .changing, ["cmd+backspace"], ["d d"])
        case .delete_for_good: return ("Delete Permanently", .changing, ["cmd+alt+backspace"], ["d D"])
        case .undo: return ("Undo", .changing, ["cmd+z"], ["u"])
        case .redo: return ("Redo", .changing, ["cmd+shift+z"], ["U", "ctrl+r"])
        case .stop_change: return ("Stop Current Operation", .changing, ["cmd+."], [])
        case .pause_change: return ("Pause or Resume Operation", .changing, ["cmd+alt+."], [])

        case .command_palette: return ("Command Palette", .program, ["cmd+shift+p"], [])
        case .show_keys: return ("Keyboard Shortcuts", .program, ["cmd+/", "f1"], ["?"])
        case .open_settings: return ("Settings…", .program, ["cmd+,"], [])
        case .open_settings_file: return ("Open Settings File", .program, ["cmd+alt+,"], [])
        case .about: return ("About \(Product.name)", .program, [], [])
        case .quit: return ("Quit \(Product.name)", .program, ["cmd+q"], [])
        }
    }

    public var title: String { info.title }
    /// Where no heading or menu says that it is a place to go to.
    public var titleAlone: String { rawValue.hasPrefix("go_") ? "Go to " + title : title }
    /// Needs `file_changes = true`.
    public var changesFiles: Bool { info.group == .changing && self != .copy_files }

    /// While a text field is in use these keys belong to the text.
    public var yieldsToText: Bool { [.select_all, .copy_files, .cut_files, .paste, .undo, .redo, .parent_folder, .open, .trash, .unfold, .fold].contains(self) }

    /// What commands were called before; a search still finds them.
    static let formerTitles: [Command: String] = [
        .enter_folder: "Into the folder",
        .parent_folder: "Out to the folder above",
        .unfold: "Open the folder in the list",
        .fold: "Close the folder in the list",
        .half_page_down: "Half a page down",
        .half_page_up: "Half a page up",
        .page_down: "A page down",
        .page_up: "A page up",
        .go_trash: "The Trash",
        .recent_places: "Recent places",
        .connect_server: "Connect to a server",
        .eject: "Eject the disk",
        .go_root: "The whole disk",
        .edit_path: "Type a path",
        .refresh: "Read the folder again",
        .search: "Search below this folder",
        .select_down: "Select downwards",
        .select_up: "Select upwards",
        .toggle_selection: "Select or unselect this one",
        .select_range: "Select while moving",
        .invert_selection: "Turn the selection around",
        .select_pattern: "Select by pattern",
        .quick_preview: "Quick preview",
        .toggle_preview: "Preview at the side",
        .two_panes: "Two folders side by side",
        .folder_sizes: "Measure the folders",
        .bigger: "Bigger",
        .smaller: "Smaller",
        .usual_zoom: "Usual zoom",
        .sort_changed: "Sort by date changed",
        .reverse_sort: "Turn the order around",
        .group_none: "Without groups",
        .group_changed: "Group by date changed",
        .forget_view: "Forget this folder’s view",
        .reopen_tab: "Open the closed tab again",
        .open_in_tab: "Open in a new tab",
        .open_in_background_tab: "Open in a tab behind",
        .open_on_other_side: "Open on the other side",
        .tab_to_window: "Give the tab a window of its own",
        .open_in_window: "Open in a new window",
        .look_inside: "Look inside",
        .show_original: "Show the original",
        .open_terminal: "Terminal here",
        .copy_path: "Copy the path",
        .copy_name: "Copy the name",
        .pin_folder: "Pin or unpin the folder",
        .show_menu: "Menu for the selected files",
        .cut_files: "Cut, to move it with Paste",
        .move_here: "Move here what was copied",
        .copy_to_other: "Copy to the other side",
        .move_to_other: "Move to the other side",
        .make_alias: "Make an alias",
        .make_link: "Make a link",
        .rename_many: "Rename many",
        .folder_with_selection: "New folder with the selection",
        .empty_trash: "Empty the Trash",
        .new_file: "New empty file",
        .trash: "Move to the Trash",
        .delete_for_good: "Delete for good",
        .redo: "Do it again",
        .stop_change: "Stop copying",
        .pause_change: "Pause or go on copying",
        .command_palette: "All commands",
        .show_keys: "All keys",
    ]

    /// Other words people look for.
    public var otherWords: [String] { moreWords + (Command.formerTitles[self].map { [$0] } ?? []) }
    private var moreWords: [String] {
        switch self {
        case .trash: return ["Delete", "Remove", "Bin"]
        case .filter, .search: return ["Find"]
        case .open_settings: return ["Preferences", "Options", "Colors", "Colours", "Theme"]
        case .open_settings_file: return ["config.toml", "Edit"]
        case .toggle_preview: return ["Pane", "Hide"]
        case .folder_sizes: return ["Calculate", "Disk usage"]
        case .show_info: return ["Inspector", "Permissions", "Properties", "Checksum", "Lock"]
        case .new_folder: return ["Directory", "Create"]
        case .refresh: return ["Reload", "Update"]
        case .show_keys: return ["Shortcuts", "Help"]
        case .open_terminal: return ["Shell", "Console"]
        case .toggle_hidden: return ["Hide", "Dotfiles", "Invisible"]
        case .look_inside: return ["Archive", "Zip", "Browse"]
        case .pin_folder: return ["Bookmark", "Favorite", "Favourite", "Unpin", "Add"]
        case .toggle_sidebar: return ["Hide"]
        case .two_panes: return ["Dual pane", "Two panes", "Side by side"]
        case .delete_for_good: return ["Delete immediately", "Remove"]
        case .new_file: return ["Create", "Text", "Template", "Document"]
        case .select_range: return ["Select range", "Visual"]
        case .stop_change: return ["Cancel", "Abort"]
        case .pause_change: return ["Continue"]
        case .go_root: return ["Computer", "Macintosh HD", "Root"]
        case .show_menu: return ["Right click"]
        case .edit_path: return ["Go to"]
        case .full_screen: return ["Maximize"]
        case .edit_tags: return ["Colour", "Color", "Label", "Red", "Green", "Blue"]
        case .share: return ["Send", "AirDrop", "Mail"]
        case .connect_server: return ["Network", "smb"]
        case .eject: return ["Unmount", "Disconnect"]
        case .go_applications: return ["Programs", "Apps"]
        case .bigger: return ["Zoom in", "Larger text", "Larger pictures"]
        case .smaller: return ["Zoom out", "Smaller text", "Smaller pictures"]
        case .usual_zoom: return ["Actual", "Reset"]
        case .view_grid: return ["Icons", "Thumbnails"]
        case .unfold: return ["Expand", "Tree", "Unfold"]
        case .fold: return ["Collapse", "Fold"]
        case .forget_view: return ["Reset", "Usual view"]
        case .recent_files: return ["History", "Opened", "Last"]
        case .show_original: return ["Target", "Alias", "Link"]
        case .open_on_other_side: return ["Split"]
        case .tab_to_window: return ["Detach", "Split view", "Move"]
        case .recent_places: return ["History", "Visited", "Pinned", "Disks"]
        default: return []
        }
    }
    /// One presses these, but nobody looks for them in a list.
    public var isOnlyAKey: Bool { isArrow || [.half_page_down, .half_page_up, .last_tab].contains(self) || rawValue.hasPrefix("tab_") }

    /// These go to the files from a text that was typed there, where the arrows have nothing else to do.
    public var isArrow: Bool { [.up, .down, .page_up, .page_down, .first, .last, .select_up, .select_down, .parent_folder, .enter_folder].contains(self) }
    /// The Edit menu does these for a text that is being written.
    public var isOfEditMenu: Bool { [.select_all, .copy_files, .cut_files, .paste, .undo, .redo].contains(self) }
}
