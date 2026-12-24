/// Everything the program can do, with its usual keys. Keys, menus, buttons, the page of keys and
/// docs/keys.md all come from this list.
public enum Command: String, CaseIterable, Sendable {
    case down, up, enter_folder, parent_folder, open, first, last, half_page_down, half_page_up, page_down, page_up
    case back, forward, go_home, go_desktop, go_documents, go_downloads, go_root, edit_path, refresh
    case filter, search
    case select_down, select_up, toggle_selection, select_range, select_all, invert_selection, select_pattern, clear
    case quick_preview, toggle_preview, toggle_sidebar, toggle_hidden, view_list, view_columns
    case sort_name, sort_kind, sort_size, sort_changed, sort_created, sort_added, reverse_sort
    case new_tab, close_tab, reopen_tab, next_tab, previous_tab, open_in_tab, open_in_background_tab
    case tab_1, tab_2, tab_3, tab_4, tab_5, tab_6, tab_7, tab_8, last_tab
    case new_window, open_in_window, close_window, switch_area
    case open_with, look_inside, show_in_finder, open_terminal, copy_path, copy_name, pin_folder, show_menu
    case copy_files, cut_files, paste, move_here, duplicate, rename, new_folder, new_file, trash, delete_for_good, undo, redo, stop_change
    case show_keys, open_settings, quit

    public enum Group: String, CaseIterable, Sendable {
        case moving = "Moving", going = "Going places", finding = "Finding", selecting = "Selecting", looking = "Looking", sorting = "Sorting"
        case tabs = "Tabs and windows", files = "Files", changing = "Changing files", program = "Program"
    }

    public var info: (title: String, group: Group, keys: [String]) {
        switch self {
        case .down: return ("Down", .moving, ["j", "down"])
        case .up: return ("Up", .moving, ["k", "up"])
        case .enter_folder: return ("Into the folder", .moving, ["l", "right"])
        case .parent_folder: return ("Out to the folder above", .moving, ["h", "left", "backspace", "cmd+up"])
        case .open: return ("Open", .moving, ["return", "o", "cmd+down", "cmd+o"])
        case .first: return ("First item", .moving, ["g g", "home"])
        case .last: return ("Last item", .moving, ["G", "end"])
        case .half_page_down: return ("Half a page down", .moving, ["ctrl+d"])
        case .half_page_up: return ("Half a page up", .moving, ["ctrl+u"])
        case .page_down: return ("A page down", .moving, ["ctrl+f", "pagedown"])
        case .page_up: return ("A page up", .moving, ["ctrl+b", "pageup"])

        case .back: return ("Back", .going, ["ctrl+o", "cmd+[", "alt+left"])
        case .forward: return ("Forward", .going, ["ctrl+i", "cmd+]", "alt+right"])
        case .go_home: return ("Home", .going, ["g h", "~", "cmd+shift+h"])
        case .go_desktop: return ("Desktop", .going, ["g e", "cmd+shift+d"])
        case .go_documents: return ("Documents", .going, ["g o", "cmd+shift+o"])
        case .go_downloads: return ("Downloads", .going, ["g d", "cmd+alt+l"])
        case .go_root: return ("The whole disk", .going, ["g /", "cmd+shift+c"])
        case .edit_path: return ("Type a path", .going, [":", "cmd+l", "cmd+shift+g"])
        case .refresh: return ("Read the folder again", .going, ["R", "cmd+r", "f5"])

        case .filter: return ("Filter this folder", .finding, ["/", "cmd+f"])
        case .search: return ("Search below this folder", .finding, ["F", "cmd+shift+f"])

        case .select_down: return ("Select downwards", .selecting, ["J", "shift+down"])
        case .select_up: return ("Select upwards", .selecting, ["K", "shift+up"])
        case .toggle_selection: return ("Select or unselect this one", .selecting, ["s", "ctrl+space"])
        case .select_range: return ("Select while moving", .selecting, ["v"])
        case .select_all: return ("Select all", .selecting, ["cmd+a"])
        case .invert_selection: return ("Turn the selection around", .selecting, ["*", "cmd+shift+i"])
        case .select_pattern: return ("Select by pattern", .selecting, ["+", "cmd+s"])
        case .clear: return ("Clear filter and selection", .selecting, ["escape"])

        case .quick_preview: return ("Quick preview", .looking, ["space", "cmd+y"])
        case .toggle_preview: return ("Preview at the side", .looking, ["i", "cmd+shift+p", "f8"])
        case .toggle_sidebar: return ("Sidebar", .looking, ["b", "cmd+alt+s", "f9"])
        case .toggle_hidden: return ("Hidden files", .looking, [".", "cmd+shift+."])
        case .view_list: return ("View as list", .looking, ["z l", "cmd+2"])
        case .view_columns: return ("View as columns", .looking, ["z c", "cmd+3"])

        case .sort_name: return ("Sort by name", .sorting, [", n"])
        case .sort_kind: return ("Sort by kind", .sorting, [", k"])
        case .sort_size: return ("Sort by size", .sorting, [", s"])
        case .sort_changed: return ("Sort by date changed", .sorting, [", c"])
        case .sort_created: return ("Sort by date created", .sorting, [", b"])
        case .sort_added: return ("Sort by date added", .sorting, [", a"])
        case .reverse_sort: return ("Turn the order around", .sorting, [", r"])

        case .new_tab: return ("New tab", .tabs, ["t", "cmd+t"])
        case .close_tab: return ("Close tab", .tabs, ["cmd+w"])
        case .reopen_tab: return ("Open the closed tab again", .tabs, ["cmd+shift+t"])
        case .next_tab: return ("Next tab", .tabs, ["g t", "ctrl+tab", "cmd+shift+]"])
        case .previous_tab: return ("Previous tab", .tabs, ["g T", "ctrl+shift+tab", "cmd+shift+["])
        case .open_in_tab: return ("Open in a new tab", .tabs, ["T", "cmd+return"])
        case .open_in_background_tab: return ("Open in a tab behind", .tabs, ["cmd+shift+return"])
        case .tab_1: return ("Tab 1", .tabs, ["alt+1"])
        case .tab_2: return ("Tab 2", .tabs, ["alt+2"])
        case .tab_3: return ("Tab 3", .tabs, ["alt+3"])
        case .tab_4: return ("Tab 4", .tabs, ["alt+4"])
        case .tab_5: return ("Tab 5", .tabs, ["alt+5"])
        case .tab_6: return ("Tab 6", .tabs, ["alt+6"])
        case .tab_7: return ("Tab 7", .tabs, ["alt+7"])
        case .tab_8: return ("Tab 8", .tabs, ["alt+8"])
        case .last_tab: return ("Last tab", .tabs, ["alt+9"])
        case .new_window: return ("New window", .tabs, ["cmd+n"])
        case .open_in_window: return ("Open in a new window", .tabs, ["shift+return"])
        case .close_window: return ("Close window", .tabs, ["cmd+shift+w"])
        case .switch_area: return ("Between sidebar and files", .tabs, ["tab", "shift+tab"])

        case .open_with: return ("Open with…", .files, ["O"])
        case .look_inside: return ("Look inside a package", .files, ["L"])
        case .show_in_finder: return ("Show in Finder", .files, ["g f"])
        case .open_terminal: return ("Terminal here", .files, ["!", "f4"])
        case .copy_path: return ("Copy the path", .files, ["c p", "cmd+alt+c"])
        case .copy_name: return ("Copy the name", .files, ["c n"])
        case .pin_folder: return ("Pin or unpin the folder", .files, ["m", "cmd+ctrl+t"])
        case .show_menu: return ("Menu for the selected files", .files, ["ctrl+return"])

        case .copy_files: return ("Copy", .changing, ["y", "cmd+c"])
        case .cut_files: return ("Cut, to move it with Paste", .changing, ["x", "cmd+x"])
        case .paste: return ("Paste", .changing, ["p", "cmd+v"])
        case .move_here: return ("Move here what was copied", .changing, ["P", "cmd+alt+v"])
        case .duplicate: return ("Duplicate", .changing, ["c c", "cmd+d"])
        case .rename: return ("Rename", .changing, ["r", "f2"])
        case .new_folder: return ("New folder", .changing, ["a", "cmd+shift+n"])
        case .new_file: return ("New empty file", .changing, ["A", "cmd+alt+n"])
        case .trash: return ("Move to the Trash", .changing, ["d d", "cmd+backspace"])
        case .delete_for_good: return ("Delete for good, after a question", .changing, ["d D", "cmd+alt+backspace"])
        case .undo: return ("Undo", .changing, ["u", "cmd+z"])
        case .redo: return ("Do it again", .changing, ["U", "cmd+shift+z", "ctrl+r"])
        case .stop_change: return ("Stop copying", .changing, ["cmd+."])

        case .show_keys: return ("All keys", .program, ["?", "f1"])
        case .open_settings: return ("Settings file", .program, ["cmd+,"])
        case .quit: return ("Quit", .program, ["cmd+q"])
        }
    }

    public var title: String { info.title }
    /// Needs `file_changes = true`.
    public var changesFiles: Bool { info.group == .changing && self != .copy_files }

    /// While a text field is in use these keys belong to the text.
    public var yieldsToText: Bool { [.select_all, .copy_files, .cut_files, .paste, .undo, .redo, .parent_folder, .open, .trash].contains(self) }
}
