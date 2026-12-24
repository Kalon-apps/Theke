# Keys

Usually letters type a name: the folder shows only what fits, and `return` opens what is marked. With `keys = "vim"` under `[general]` in `~/.config/theke/config.toml` letters are keys as well; everything in the first column works in both.

Every key can be changed under `[keys]` in the same file. Write the name of the command and its keys, for example `down = ["down", "ctrl+n"]`. Two keys with a space between them are pressed one after the other. `cmd+shift+p` in the program finds every command, and `cmd+/` shows this list with your own keys.

This page is made by `scripts/make-docs.sh` from the list in `Command.swift`.

## Moving

| | Keys | More with `keys = "vim"` | Name in the settings |
| --- | --- | --- | --- |
| Down | `down` | `j` | `down` |
| Up | `up` | `k` | `up` |
| Into the folder | `right` | `l` | `enter_folder` |
| Out to the folder above | `left` `cmd+up` | `h` `backspace` | `parent_folder` |
| Open the folder in the list | `cmd+right` | `z o` | `unfold` |
| Close the folder in the list | `cmd+left` | `z x` | `fold` |
| Open | `return` `cmd+down` `cmd+o` | `o` | `open` |
| First item | `home` | `g g` | `first` |
| Last item | `end` | `G` | `last` |
| Half a page down |  | `ctrl+d` | `half_page_down` |
| Half a page up |  | `ctrl+u` | `half_page_up` |
| A page down | `pagedown` | `ctrl+f` | `page_down` |
| A page up | `pageup` | `ctrl+b` | `page_up` |

## Going places

| | Keys | More with `keys = "vim"` | Name in the settings |
| --- | --- | --- | --- |
| Back | `cmd+[` | `ctrl+o` | `back` |
| Forward | `cmd+]` | `ctrl+i` | `forward` |
| Home | `cmd+shift+h` | `g h` `~` | `go_home` |
| Desktop | `cmd+shift+d` | `g e` | `go_desktop` |
| Documents | `cmd+shift+o` | `g o` | `go_documents` |
| Downloads | `cmd+alt+l` | `g d` | `go_downloads` |
| Applications | `cmd+shift+a` | `g a` | `go_applications` |
| The Trash |  | `g x` | `go_trash` |
| The whole disk | `cmd+shift+c` | `g /` | `go_root` |
| Recent places | `cmd+ctrl+r` | `g r` | `recent_places` |
| Recent files |  | `g R` | `recent_files` |
| Type a path | `cmd+l` `cmd+shift+g` | `:` | `edit_path` |
| Connect to a server | `cmd+k` | `g s` | `connect_server` |
| Eject the disk | `cmd+e` | `g E` | `eject` |
| Read the folder again | `f5` | `R` | `refresh` |

## Finding

| | Keys | More with `keys = "vim"` | Name in the settings |
| --- | --- | --- | --- |
| Filter this folder | `cmd+f` | `/` | `filter` |
| Search below this folder | `cmd+shift+f` | `F` | `search` |

## Selecting

| | Keys | More with `keys = "vim"` | Name in the settings |
| --- | --- | --- | --- |
| Select downwards | `shift+down` | `J` | `select_down` |
| Select upwards | `shift+up` | `K` | `select_up` |
| Select or unselect this one | `ctrl+space` | `s` | `toggle_selection` |
| Select while moving |  | `v` | `select_range` |
| Select all | `cmd+a` |  | `select_all` |
| Turn the selection around | `cmd+shift+i` | `*` | `invert_selection` |
| Select by pattern | `cmd+s` | `+` | `select_pattern` |
| Clear filter and selection | `escape` |  | `clear` |

## Looking

| | Keys | More with `keys = "vim"` | Name in the settings |
| --- | --- | --- | --- |
| Quick preview | `space` `cmd+y` |  | `quick_preview` |
| Info | `cmd+i` | `I` | `show_info` |
| Preview at the side | `cmd+alt+p` `f8` | `i` | `toggle_preview` |
| Sidebar | `cmd+b` `cmd+alt+s` `f9` | `b` | `toggle_sidebar` |
| Hidden files | `cmd+shift+.` | `.` | `toggle_hidden` |
| View as list | `cmd+shift+1` `cmd+alt+1` | `z l` | `view_list` |
| View as columns | `cmd+shift+2` `cmd+alt+2` | `z c` | `view_columns` |
| View as grid | `cmd+alt+3` | `z g` | `view_grid` |
| Two folders side by side | `f3` | `z 2` | `two_panes` |
| Measure the folders |  | `z s` | `folder_sizes` |
| Full screen | `cmd+ctrl+f` |  | `full_screen` |
| Bigger | `cmd++` `cmd+=` |  | `bigger` |
| Smaller | `cmd+-` |  | `smaller` |
| Usual zoom | `cmd+0` |  | `usual_zoom` |

## Sorting

| | Keys | More with `keys = "vim"` | Name in the settings |
| --- | --- | --- | --- |
| Sort by name |  | `, n` | `sort_name` |
| Sort by kind |  | `, k` | `sort_kind` |
| Sort by size |  | `, s` | `sort_size` |
| Sort by date changed |  | `, c` | `sort_changed` |
| Sort by date created |  | `, b` | `sort_created` |
| Sort by date added |  | `, a` | `sort_added` |
| Turn the order around |  | `, r` | `reverse_sort` |
| Without groups |  | `, N` | `group_none` |
| Group by kind |  | `, K` | `group_kind` |
| Group by date changed |  | `, C` | `group_changed` |
| Group by size |  | `, S` | `group_size` |
| Forget this folder’s view |  | `, d` | `forget_view` |

## Tabs and windows

| | Keys | More with `keys = "vim"` | Name in the settings |
| --- | --- | --- | --- |
| New tab | `cmd+t` | `t` | `new_tab` |
| Close tab | `cmd+w` |  | `close_tab` |
| Open the closed tab again | `cmd+shift+t` |  | `reopen_tab` |
| Next tab | `ctrl+tab` `cmd+shift+]` | `g t` | `next_tab` |
| Previous tab | `ctrl+shift+tab` `cmd+shift+[` | `g T` | `previous_tab` |
| Open in a new tab | `cmd+return` | `T` | `open_in_tab` |
| Open in a tab behind | `cmd+shift+return` |  | `open_in_background_tab` |
| Open on the other side | `cmd+alt+return` |  | `open_on_other_side` |
| Give the tab a window of its own |  | `g w` | `tab_to_window` |
| Tab 1 | `cmd+1` |  | `tab_1` |
| Tab 2 | `cmd+2` |  | `tab_2` |
| Tab 3 | `cmd+3` |  | `tab_3` |
| Tab 4 | `cmd+4` |  | `tab_4` |
| Tab 5 | `cmd+5` |  | `tab_5` |
| Tab 6 | `cmd+6` |  | `tab_6` |
| Tab 7 | `cmd+7` |  | `tab_7` |
| Tab 8 | `cmd+8` |  | `tab_8` |
| Last tab | `cmd+9` |  | `last_tab` |
| New window | `cmd+n` |  | `new_window` |
| Open in a new window | `shift+return` |  | `open_in_window` |
| Close window | `cmd+shift+w` |  | `close_window` |
| Between sidebar and files | `tab` `shift+tab` |  | `switch_area` |

## Files

| | Keys | More with `keys = "vim"` | Name in the settings |
| --- | --- | --- | --- |
| Open with… |  | `O` | `open_with` |
| Look inside |  | `L` | `look_inside` |
| Share |  | `S` | `share` |
| Show in Finder | `cmd+alt+r` | `g f` | `show_in_finder` |
| Show the original |  | `g l` | `show_original` |
| Terminal here | `ctrl+`` `f4` | `!` | `open_terminal` |
| Copy the path | `cmd+alt+c` | `c p` | `copy_path` |
| Copy the name |  | `c n` | `copy_name` |
| Pin or unpin the folder | `cmd+ctrl+t` | `m` | `pin_folder` |
| Menu for the selected files | `ctrl+return` |  | `show_menu` |

## Changing files

| | Keys | More with `keys = "vim"` | Name in the settings |
| --- | --- | --- | --- |
| Copy | `cmd+c` | `y` | `copy_files` |
| Cut, to move it with Paste | `cmd+x` | `x` | `cut_files` |
| Paste | `cmd+v` | `p` | `paste` |
| Move here what was copied | `cmd+alt+v` | `P` | `move_here` |
| Copy to the other side | `f6` | `c o` | `copy_to_other` |
| Move to the other side | `shift+f6` | `c O` | `move_to_other` |
| Duplicate | `cmd+d` | `c c` | `duplicate` |
| Make an alias | `cmd+ctrl+a` | `c l` | `make_alias` |
| Make a link |  | `c L` | `make_link` |
| Rename | `cmd+r` `f2` | `r` | `rename` |
| Rename many | `cmd+shift+r` `shift+f2` | `c r` | `rename_many` |
| New folder | `cmd+shift+n` | `a` | `new_folder` |
| New folder with the selection | `cmd+ctrl+n` | `c a` | `folder_with_selection` |
| New empty file | `cmd+alt+n` | `A` | `new_file` |
| Compress | `cmd+alt+z` | `c z` | `compress` |
| Compress as… |  | `c Z` | `compress_as` |
| Extract here | `cmd+alt+x` | `c x` | `extract` |
| Extract to… |  | `c X` | `extract_to` |
| Tags |  | `c t` | `edit_tags` |
| Move to the Trash | `cmd+backspace` | `d d` | `trash` |
| Put back |  | `d p` | `put_back` |
| Empty the Trash | `cmd+shift+backspace` | `d E` | `empty_trash` |
| Delete for good | `cmd+alt+backspace` | `d D` | `delete_for_good` |
| Undo | `cmd+z` | `u` | `undo` |
| Do it again | `cmd+shift+z` | `U` `ctrl+r` | `redo` |
| Stop copying | `cmd+.` |  | `stop_change` |
| Pause or go on copying | `cmd+alt+.` |  | `pause_change` |

## Program

| | Keys | More with `keys = "vim"` | Name in the settings |
| --- | --- | --- | --- |
| All commands | `cmd+shift+p` |  | `command_palette` |
| All keys | `cmd+/` `f1` | `?` | `show_keys` |
| Settings | `cmd+,` |  | `open_settings` |
| Settings file | `cmd+alt+,` |  | `open_settings_file` |
| About Theke |  |  | `about` |
| Quit | `cmd+q` |  | `quit` |
