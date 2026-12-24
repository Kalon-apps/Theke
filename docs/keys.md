# Keys

Every key can be changed under `[keys]` in `~/.config/theke/config.toml`. Write the name of the command and its keys, for example `down = ["j", "ctrl+n"]`. Two keys with a space between them are pressed one after the other. `?` in the program shows this list with your own keys.

This page is made by `scripts/make-docs.sh` from the list in `Command.swift`.

## Moving

| | Keys | Name in the settings |
| --- | --- | --- |
| Down | `j` `down` | `down` |
| Up | `k` `up` | `up` |
| Into the folder | `l` `right` | `enter_folder` |
| Out to the folder above | `h` `left` `backspace` `cmd+up` | `parent_folder` |
| Open | `return` `o` `cmd+down` `cmd+o` | `open` |
| First item | `g g` `home` | `first` |
| Last item | `G` `end` | `last` |
| Half a page down | `ctrl+d` | `half_page_down` |
| Half a page up | `ctrl+u` | `half_page_up` |
| A page down | `ctrl+f` `pagedown` | `page_down` |
| A page up | `ctrl+b` `pageup` | `page_up` |

## Going places

| | Keys | Name in the settings |
| --- | --- | --- |
| Back | `ctrl+o` `cmd+[` `alt+left` | `back` |
| Forward | `ctrl+i` `cmd+]` `alt+right` | `forward` |
| Home | `g h` `~` `cmd+shift+h` | `go_home` |
| Desktop | `g e` `cmd+shift+d` | `go_desktop` |
| Documents | `g o` `cmd+shift+o` | `go_documents` |
| Downloads | `g d` `cmd+alt+l` | `go_downloads` |
| The whole disk | `g /` `cmd+shift+c` | `go_root` |
| Type a path | `:` `cmd+l` `cmd+shift+g` | `edit_path` |
| Read the folder again | `R` `cmd+r` `f5` | `refresh` |

## Finding

| | Keys | Name in the settings |
| --- | --- | --- |
| Filter this folder | `/` `cmd+f` | `filter` |
| Search below this folder | `F` `cmd+shift+f` | `search` |

## Selecting

| | Keys | Name in the settings |
| --- | --- | --- |
| Select downwards | `J` `shift+down` | `select_down` |
| Select upwards | `K` `shift+up` | `select_up` |
| Select or unselect this one | `s` `ctrl+space` | `toggle_selection` |
| Select while moving | `v` | `select_range` |
| Select all | `cmd+a` | `select_all` |
| Turn the selection around | `*` `cmd+shift+i` | `invert_selection` |
| Select by pattern | `+` `cmd+s` | `select_pattern` |
| Clear filter and selection | `escape` | `clear` |

## Looking

| | Keys | Name in the settings |
| --- | --- | --- |
| Quick preview | `space` `cmd+y` | `quick_preview` |
| Preview at the side | `i` `cmd+shift+p` `f8` | `toggle_preview` |
| Sidebar | `b` `cmd+alt+s` `f9` | `toggle_sidebar` |
| Hidden files | `.` `cmd+shift+.` | `toggle_hidden` |
| View as list | `z l` `cmd+2` | `view_list` |
| View as columns | `z c` `cmd+3` | `view_columns` |

## Sorting

| | Keys | Name in the settings |
| --- | --- | --- |
| Sort by name | `, n` | `sort_name` |
| Sort by kind | `, k` | `sort_kind` |
| Sort by size | `, s` | `sort_size` |
| Sort by date changed | `, c` | `sort_changed` |
| Sort by date created | `, b` | `sort_created` |
| Sort by date added | `, a` | `sort_added` |
| Turn the order around | `, r` | `reverse_sort` |

## Tabs and windows

| | Keys | Name in the settings |
| --- | --- | --- |
| New tab | `t` `cmd+t` | `new_tab` |
| Close tab | `cmd+w` | `close_tab` |
| Open the closed tab again | `cmd+shift+t` | `reopen_tab` |
| Next tab | `g t` `ctrl+tab` `cmd+shift+]` | `next_tab` |
| Previous tab | `g T` `ctrl+shift+tab` `cmd+shift+[` | `previous_tab` |
| Open in a new tab | `T` `cmd+return` | `open_in_tab` |
| Open in a tab behind | `cmd+shift+return` | `open_in_background_tab` |
| Tab 1 | `alt+1` | `tab_1` |
| Tab 2 | `alt+2` | `tab_2` |
| Tab 3 | `alt+3` | `tab_3` |
| Tab 4 | `alt+4` | `tab_4` |
| Tab 5 | `alt+5` | `tab_5` |
| Tab 6 | `alt+6` | `tab_6` |
| Tab 7 | `alt+7` | `tab_7` |
| Tab 8 | `alt+8` | `tab_8` |
| Last tab | `alt+9` | `last_tab` |
| New window | `cmd+n` | `new_window` |
| Open in a new window | `shift+return` | `open_in_window` |
| Close window | `cmd+shift+w` | `close_window` |
| Between sidebar and files | `tab` `shift+tab` | `switch_area` |

## Files

| | Keys | Name in the settings |
| --- | --- | --- |
| Open with… | `O` | `open_with` |
| Look inside a package | `L` | `look_inside` |
| Show in Finder | `g f` | `show_in_finder` |
| Terminal here | `!` `f4` | `open_terminal` |
| Copy the path | `c p` `cmd+alt+c` | `copy_path` |
| Copy the name | `c n` | `copy_name` |
| Pin or unpin the folder | `m` `cmd+ctrl+t` | `pin_folder` |
| Menu for the selected files | `ctrl+return` | `show_menu` |

## Changing files

| | Keys | Name in the settings |
| --- | --- | --- |
| Copy | `y` `cmd+c` | `copy_files` |
| Cut, to move it with Paste | `x` `cmd+x` | `cut_files` |
| Paste | `p` `cmd+v` | `paste` |
| Move here what was copied | `P` `cmd+alt+v` | `move_here` |
| Duplicate | `c c` `cmd+d` | `duplicate` |
| Rename | `r` `f2` | `rename` |
| New folder | `a` `cmd+shift+n` | `new_folder` |
| New empty file | `A` `cmd+alt+n` | `new_file` |
| Move to the Trash | `d d` `cmd+backspace` | `trash` |
| Delete for good, after a question | `d D` `cmd+alt+backspace` | `delete_for_good` |
| Undo | `u` `cmd+z` | `undo` |
| Do it again | `U` `cmd+shift+z` `ctrl+r` | `redo` |
| Stop copying | `cmd+.` | `stop_change` |

## Program

| | Keys | Name in the settings |
| --- | --- | --- |
| All keys | `?` `f1` | `show_keys` |
| Settings file | `cmd+,` | `open_settings` |
| Quit | `cmd+q` | `quit` |
