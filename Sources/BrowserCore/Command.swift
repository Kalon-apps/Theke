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
        case moving = "Moving", going = "Going places", finding = "Finding", selecting = "Selecting", looking = "Looking", sorting = "Sorting"
        case tabs = "Tabs and windows", files = "Files", changing = "Changing files", program = "Program"
    }

    /// `keys` work always, `vim` only with keys = "vim" in the settings.
    public var info: (title: String, group: Group, keys: [String], vim: [String]) {
        switch self {
        case .down: return ("Down", .moving, ["down"], ["j"])
        case .up: return ("Up", .moving, ["up"], ["k"])
        case .enter_folder: return ("Into the folder", .moving, ["right"], ["l"])
        case .parent_folder: return ("Out to the folder above", .moving, ["left", "cmd+up"], ["h", "backspace"])
        case .unfold: return ("Open the folder in the list", .moving, ["cmd+right"], ["z o"])
        case .fold: return ("Close the folder in the list", .moving, ["cmd+left"], ["z x"])
        case .open: return ("Open", .moving, ["return", "cmd+down", "cmd+o"], ["o"])
        case .first: return ("First item", .moving, ["home"], ["g g"])
        case .last: return ("Last item", .moving, ["end"], ["G"])
        case .half_page_down: return ("Half a page down", .moving, [], ["ctrl+d"])
        case .half_page_up: return ("Half a page up", .moving, [], ["ctrl+u"])
        case .page_down: return ("A page down", .moving, ["pagedown"], ["ctrl+f"])
        case .page_up: return ("A page up", .moving, ["pageup"], ["ctrl+b"])

        case .back: return ("Back", .going, ["cmd+["], ["ctrl+o"])
        case .forward: return ("Forward", .going, ["cmd+]"], ["ctrl+i"])
        case .go_home: return ("Home", .going, ["cmd+shift+h"], ["g h", "~"])
        case .go_desktop: return ("Desktop", .going, ["cmd+shift+d"], ["g e"])
        case .go_documents: return ("Documents", .going, ["cmd+shift+o"], ["g o"])
        case .go_downloads: return ("Downloads", .going, ["cmd+alt+l"], ["g d"])
        case .go_applications: return ("Applications", .going, ["cmd+shift+a"], ["g a"])
        case .go_trash: return ("The Trash", .going, [], ["g x"])
        case .recent_places: return ("Recent places", .going, ["cmd+ctrl+r"], ["g r"])
        case .recent_files: return ("Recent files", .going, [], ["g R"])
        case .connect_server: return ("Connect to a server", .going, ["cmd+k"], ["g s"])
        case .eject: return ("Eject the disk", .going, ["cmd+e"], ["g E"])
        case .go_root: return ("The whole disk", .going, ["cmd+shift+c"], ["g /"])
        case .edit_path: return ("Type a path", .going, ["cmd+l", "cmd+shift+g"], [":"])
        case .refresh: return ("Read the folder again", .going, ["f5"], ["R"])

        case .filter: return ("Filter this folder", .finding, ["cmd+f"], ["/"])
        case .search: return ("Search below this folder", .finding, ["cmd+shift+f"], ["F"])

        case .select_down: return ("Select downwards", .selecting, ["shift+down"], ["J"])
        case .select_up: return ("Select upwards", .selecting, ["shift+up"], ["K"])
        case .toggle_selection: return ("Select or unselect this one", .selecting, ["ctrl+space"], ["s"])
        case .select_range: return ("Select while moving", .selecting, [], ["v"])
        case .select_all: return ("Select all", .selecting, ["cmd+a"], [])
        case .invert_selection: return ("Turn the selection around", .selecting, ["cmd+shift+i"], ["*"])
        case .select_pattern: return ("Select by pattern", .selecting, ["cmd+s"], ["+"])
        case .clear: return ("Clear filter and selection", .selecting, ["escape"], [])

        case .quick_preview: return ("Quick preview", .looking, ["space", "cmd+y"], [])
        case .toggle_preview: return ("Preview at the side", .looking, ["cmd+alt+p", "f8"], ["i"])
        case .show_info: return ("Info", .looking, ["cmd+i"], ["I"])
        case .toggle_sidebar: return ("Sidebar", .looking, ["cmd+b", "cmd+alt+s", "f9"], ["b"])
        case .toggle_hidden: return ("Hidden files", .looking, ["cmd+shift+."], ["."])
        case .view_list: return ("View as list", .looking, ["cmd+shift+1", "cmd+alt+1"], ["z l"])
        case .view_columns: return ("View as columns", .looking, ["cmd+shift+2", "cmd+alt+2"], ["z c"])
        case .view_grid: return ("View as grid", .looking, ["cmd+alt+3"], ["z g"])
        case .two_panes: return ("Two folders side by side", .looking, ["f3"], ["z 2"])
        case .folder_sizes: return ("Measure the folders", .looking, [], ["z s"])

        case .full_screen: return ("Full screen", .looking, ["cmd+ctrl+f"], [])
        case .bigger: return ("Bigger", .looking, ["cmd++", "cmd+="], [])
        case .smaller: return ("Smaller", .looking, ["cmd+-"], [])
        case .usual_zoom: return ("Usual zoom", .looking, ["cmd+0"], [])

        case .sort_name: return ("Sort by name", .sorting, [], [", n"])
        case .sort_kind: return ("Sort by kind", .sorting, [], [", k"])
        case .sort_size: return ("Sort by size", .sorting, [], [", s"])
        case .sort_changed: return ("Sort by date changed", .sorting, [], [", c"])
        case .sort_created: return ("Sort by date created", .sorting, [], [", b"])
        case .sort_added: return ("Sort by date added", .sorting, [], [", a"])
        case .reverse_sort: return ("Turn the order around", .sorting, [], [", r"])
        case .group_none: return ("Without groups", .sorting, [], [", N"])
        case .group_kind: return ("Group by kind", .sorting, [], [", K"])
        case .group_changed: return ("Group by date changed", .sorting, [], [", C"])
        case .group_size: return ("Group by size", .sorting, [], [", S"])
        case .forget_view: return ("Forget this folder’s view", .sorting, [], [", d"])

        case .new_tab: return ("New tab", .tabs, ["cmd+t"], ["t"])
        case .close_tab: return ("Close tab", .tabs, ["cmd+w"], [])
        case .reopen_tab: return ("Open the closed tab again", .tabs, ["cmd+shift+t"], [])
        case .next_tab: return ("Next tab", .tabs, ["ctrl+tab", "cmd+shift+]"], ["g t"])
        case .previous_tab: return ("Previous tab", .tabs, ["ctrl+shift+tab", "cmd+shift+["], ["g T"])
        case .open_in_tab: return ("Open in a new tab", .tabs, ["cmd+return"], ["T"])
        case .open_in_background_tab: return ("Open in a tab behind", .tabs, ["cmd+shift+return"], [])
        case .open_on_other_side: return ("Open on the other side", .tabs, ["cmd+alt+return"], [])
        case .tab_to_window: return ("Give the tab a window of its own", .tabs, [], ["g w"])
        case .tab_1: return ("Tab 1", .tabs, ["cmd+1"], [])
        case .tab_2: return ("Tab 2", .tabs, ["cmd+2"], [])
        case .tab_3: return ("Tab 3", .tabs, ["cmd+3"], [])
        case .tab_4: return ("Tab 4", .tabs, ["cmd+4"], [])
        case .tab_5: return ("Tab 5", .tabs, ["cmd+5"], [])
        case .tab_6: return ("Tab 6", .tabs, ["cmd+6"], [])
        case .tab_7: return ("Tab 7", .tabs, ["cmd+7"], [])
        case .tab_8: return ("Tab 8", .tabs, ["cmd+8"], [])
        case .last_tab: return ("Last tab", .tabs, ["cmd+9"], [])
        case .new_window: return ("New window", .tabs, ["cmd+n"], [])
        case .open_in_window: return ("Open in a new window", .tabs, ["shift+return"], [])
        case .close_window: return ("Close window", .tabs, ["cmd+shift+w"], [])
        case .switch_area: return ("Between sidebar and files", .tabs, ["tab", "shift+tab"], [])

        case .open_with: return ("Open with…", .files, [], ["O"])
        case .look_inside: return ("Look inside", .files, [], ["L"])
        case .share: return ("Share", .files, [], ["S"])
        case .show_in_finder: return ("Show in Finder", .files, ["cmd+alt+r"], ["g f"])
        case .show_original: return ("Show the original", .files, [], ["g l"])
        case .open_terminal: return ("Terminal here", .files, ["ctrl+`", "f4"], ["!"])
        case .copy_path: return ("Copy the path", .files, ["cmd+alt+c"], ["c p"])
        case .copy_name: return ("Copy the name", .files, [], ["c n"])
        case .pin_folder: return ("Pin or unpin the folder", .files, ["cmd+ctrl+t"], ["m"])
        case .show_menu: return ("Menu for the selected files", .files, ["ctrl+return"], [])

        case .copy_files: return ("Copy", .changing, ["cmd+c"], ["y"])
        case .cut_files: return ("Cut, to move it with Paste", .changing, ["cmd+x"], ["x"])
        case .paste: return ("Paste", .changing, ["cmd+v"], ["p"])
        case .move_here: return ("Move here what was copied", .changing, ["cmd+alt+v"], ["P"])
        case .duplicate: return ("Duplicate", .changing, ["cmd+d"], ["c c"])
        case .copy_to_other: return ("Copy to the other side", .changing, ["f6"], ["c o"])
        case .move_to_other: return ("Move to the other side", .changing, ["shift+f6"], ["c O"])
        case .make_alias: return ("Make an alias", .changing, ["cmd+ctrl+a"], ["c l"])
        case .make_link: return ("Make a link", .changing, [], ["c L"])
        case .rename_many: return ("Rename many", .changing, ["cmd+shift+r", "shift+f2"], ["c r"])
        case .folder_with_selection: return ("New folder with the selection", .changing, ["cmd+ctrl+n"], ["c a"])
        case .compress: return ("Compress", .changing, ["cmd+alt+z"], ["c z"])
        case .compress_as: return ("Compress as…", .changing, [], ["c Z"])
        case .extract: return ("Extract here", .changing, ["cmd+alt+x"], ["c x"])
        case .extract_to: return ("Extract to…", .changing, [], ["c X"])
        case .edit_tags: return ("Tags", .changing, [], ["c t"])
        case .put_back: return ("Put back", .changing, [], ["d p"])
        case .empty_trash: return ("Empty the Trash", .changing, ["cmd+shift+backspace"], ["d E"])
        case .rename: return ("Rename", .changing, ["cmd+r", "f2"], ["r"])
        case .new_folder: return ("New folder", .changing, ["cmd+shift+n"], ["a"])
        case .new_file: return ("New empty file", .changing, ["cmd+alt+n"], ["A"])
        case .trash: return ("Move to the Trash", .changing, ["cmd+backspace"], ["d d"])
        case .delete_for_good: return ("Delete for good", .changing, ["cmd+alt+backspace"], ["d D"])
        case .undo: return ("Undo", .changing, ["cmd+z"], ["u"])
        case .redo: return ("Do it again", .changing, ["cmd+shift+z"], ["U", "ctrl+r"])
        case .stop_change: return ("Stop copying", .changing, ["cmd+."], [])
        case .pause_change: return ("Pause or go on copying", .changing, ["cmd+alt+."], [])

        case .command_palette: return ("All commands", .program, ["cmd+shift+p"], [])
        case .show_keys: return ("All keys", .program, ["cmd+/", "f1"], ["?"])
        case .open_settings: return ("Settings", .program, ["cmd+,"], [])
        case .open_settings_file: return ("Settings file", .program, ["cmd+alt+,"], [])
        case .about: return ("About \(Product.name)", .program, [], [])
        case .quit: return ("Quit", .program, ["cmd+q"], [])
        }
    }

    public var title: String { info.title }
    /// Needs `file_changes = true`.
    public var changesFiles: Bool { info.group == .changing && self != .copy_files }

    /// While a text field is in use these keys belong to the text.
    public var yieldsToText: Bool { [.select_all, .copy_files, .cut_files, .paste, .undo, .redo, .parent_folder, .open, .trash, .unfold, .fold].contains(self) }

    /// Other words people look for.
    public var otherWords: [String] {
        switch self {
        case .trash: return ["Delete", "Remove", "Bin"]
        case .filter, .search: return ["Find"]
        case .open_settings: return ["Preferences", "Options", "Colours", "Theme"]
        case .open_settings_file: return ["config.toml", "Edit"]
        case .toggle_preview: return ["Pane"]
        case .folder_sizes: return ["Calculate", "Disk usage"]
        case .show_info: return ["Get Info", "Inspector", "Permissions", "Properties", "Checksum", "Lock"]
        case .new_folder: return ["Directory", "Create"]
        case .new_file: return ["Create"]
        case .refresh: return ["Reload", "Update"]
        case .show_keys: return ["Shortcuts", "Help"]
        case .open_terminal: return ["Shell", "Console"]
        case .toggle_hidden: return ["Show hidden"]
        case .edit_path: return ["Go to"]
        case .pin_folder: return ["Bookmark", "Favourite"]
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
        case .open_on_other_side: return ["Split", "Side by side"]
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
