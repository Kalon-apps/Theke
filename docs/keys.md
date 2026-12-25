# Keyboard Shortcuts

By default, typing letters filters the folder, and `return` opens the marked item. With `keys = "vim"` under `[general]` in `~/.config/theke/config.toml` letters are commands as well; the shortcuts in the first column work in both.

Every shortcut can be changed in Settings under Keyboard Shortcuts, or under `[keys]` in the same file. Write the name of the command and its shortcuts, for example `down = ["down", "ctrl+n"]`. Two keys with a space between them are pressed one after the other. `cmd+shift+p` opens the Command Palette with every command, and `cmd+/` shows this list with your own shortcuts.

This page is made by `scripts/make-docs.sh` from the list in `Command.swift`.

## Navigation

| Command | Shortcuts | Also with `keys = "vim"` | Name in config.toml |
| --- | --- | --- | --- |
| Move Down | `down` | `j` | `down` |
| Move Up | `up` | `k` | `up` |
| Open Folder | `right` | `l` | `enter_folder` |
| Go to Parent Folder | `left` `cmd+up` | `h` `backspace` | `parent_folder` |
| Expand Folder | `cmd+right` | `z o` | `unfold` |
| Collapse Folder | `cmd+left` | `z x` | `fold` |
| Open | `return` `cmd+down` `cmd+o` | `o` | `open` |
| Go to First Item | `home` | `g g` | `first` |
| Go to Last Item | `end` | `G` | `last` |
| Half Page Down |  | `ctrl+d` | `half_page_down` |
| Half Page Up |  | `ctrl+u` | `half_page_up` |
| Page Down | `pagedown` | `ctrl+f` | `page_down` |
| Page Up | `pageup` | `ctrl+b` | `page_up` |

## Go

| Command | Shortcuts | Also with `keys = "vim"` | Name in config.toml |
| --- | --- | --- | --- |
| Back | `cmd+[` | `ctrl+o` | `back` |
| Forward | `cmd+]` | `ctrl+i` | `forward` |
| Home | `cmd+shift+h` | `g h` `~` | `go_home` |
| Desktop | `cmd+shift+d` | `g e` | `go_desktop` |
| Documents | `cmd+shift+o` | `g o` | `go_documents` |
| Downloads | `cmd+alt+l` | `g d` | `go_downloads` |
| Applications | `cmd+shift+a` | `g a` | `go_applications` |
| Trash |  | `g x` | `go_trash` |
| Startup Disk | `cmd+shift+c` | `g /` | `go_root` |
| Recent Folders | `cmd+ctrl+r` | `g r` | `recent_places` |
| Recent Files |  | `g R` | `recent_files` |
| Go to Folder… | `cmd+l` `cmd+shift+g` | `:` | `edit_path` |
| Connect to Server… | `cmd+k` | `g s` | `connect_server` |
| Eject | `cmd+e` | `g E` | `eject` |
| Refresh | `f5` | `R` | `refresh` |

## Search

| Command | Shortcuts | Also with `keys = "vim"` | Name in config.toml |
| --- | --- | --- | --- |
| Filter This Folder | `cmd+f` | `/` | `filter` |
| Search Subfolders | `cmd+shift+f` | `F` | `search` |

## Selection

| Command | Shortcuts | Also with `keys = "vim"` | Name in config.toml |
| --- | --- | --- | --- |
| Extend Selection Down | `shift+down` | `J` | `select_down` |
| Extend Selection Up | `shift+up` | `K` | `select_up` |
| Select or Deselect Item | `ctrl+space` | `s` | `toggle_selection` |
| Selection Mode |  | `v` | `select_range` |
| Select All | `cmd+a` |  | `select_all` |
| Invert Selection | `cmd+shift+i` | `*` | `invert_selection` |
| Select Items Matching… | `cmd+s` | `+` | `select_pattern` |
| Clear Filter and Selection | `escape` |  | `clear` |

## View

| Command | Shortcuts | Also with `keys = "vim"` | Name in config.toml |
| --- | --- | --- | --- |
| Quick Look | `space` `cmd+y` |  | `quick_preview` |
| Get Info | `cmd+i` | `I` | `show_info` |
| Show Preview | `cmd+alt+p` `f8` | `i` | `toggle_preview` |
| Show Sidebar | `cmd+b` `cmd+alt+s` `f9` | `b` | `toggle_sidebar` |
| Show Hidden Files | `cmd+shift+.` | `.` | `toggle_hidden` |
| View as List | `cmd+shift+1` `cmd+alt+1` | `z l` | `view_list` |
| View as Columns | `cmd+shift+2` `cmd+alt+2` | `z c` | `view_columns` |
| View as Grid | `cmd+alt+3` | `z g` | `view_grid` |
| Split View | `f3` | `z 2` | `two_panes` |
| Calculate Folder Sizes |  | `z s` | `folder_sizes` |
| Toggle Full Screen | `cmd+ctrl+f` |  | `full_screen` |
| Zoom In | `cmd++` `cmd+=` |  | `bigger` |
| Zoom Out | `cmd+-` |  | `smaller` |
| Actual Size | `cmd+0` |  | `usual_zoom` |

## Sort

| Command | Shortcuts | Also with `keys = "vim"` | Name in config.toml |
| --- | --- | --- | --- |
| Sort by Name |  | `, n` | `sort_name` |
| Sort by Kind |  | `, k` | `sort_kind` |
| Sort by Size |  | `, s` | `sort_size` |
| Sort by Date Modified |  | `, c` | `sort_changed` |
| Sort by Date Created |  | `, b` | `sort_created` |
| Sort by Date Added |  | `, a` | `sort_added` |
| Reverse Sort Order |  | `, r` | `reverse_sort` |
| No Grouping |  | `, N` | `group_none` |
| Group by Kind |  | `, K` | `group_kind` |
| Group by Date Modified |  | `, C` | `group_changed` |
| Group by Size |  | `, S` | `group_size` |
| Reset Folder View |  | `, d` | `forget_view` |

## Tabs & Windows

| Command | Shortcuts | Also with `keys = "vim"` | Name in config.toml |
| --- | --- | --- | --- |
| New Tab | `cmd+t` | `t` | `new_tab` |
| Close Tab | `cmd+w` |  | `close_tab` |
| Reopen Closed Tab | `cmd+shift+t` |  | `reopen_tab` |
| Next Tab | `ctrl+tab` `cmd+shift+]` | `g t` | `next_tab` |
| Previous Tab | `ctrl+shift+tab` `cmd+shift+[` | `g T` | `previous_tab` |
| Open in New Tab | `cmd+return` | `T` | `open_in_tab` |
| Open in Background Tab | `cmd+shift+return` |  | `open_in_background_tab` |
| Open in Other Pane | `cmd+alt+return` |  | `open_on_other_side` |
| Move Tab to New Window |  | `g w` | `tab_to_window` |
| Go to Tab 1 | `cmd+1` |  | `tab_1` |
| Go to Tab 2 | `cmd+2` |  | `tab_2` |
| Go to Tab 3 | `cmd+3` |  | `tab_3` |
| Go to Tab 4 | `cmd+4` |  | `tab_4` |
| Go to Tab 5 | `cmd+5` |  | `tab_5` |
| Go to Tab 6 | `cmd+6` |  | `tab_6` |
| Go to Tab 7 | `cmd+7` |  | `tab_7` |
| Go to Tab 8 | `cmd+8` |  | `tab_8` |
| Go to Last Tab | `cmd+9` |  | `last_tab` |
| New Window | `cmd+n` |  | `new_window` |
| Open in New Window | `shift+return` |  | `open_in_window` |
| Close Window | `cmd+shift+w` |  | `close_window` |
| Switch Between Sidebar and Files | `tab` `shift+tab` |  | `switch_area` |

## File

| Command | Shortcuts | Also with `keys = "vim"` | Name in config.toml |
| --- | --- | --- | --- |
| Open With… |  | `O` | `open_with` |
| Show Package Contents |  | `L` | `look_inside` |
| Share… |  | `S` | `share` |
| Show in Finder | `cmd+alt+r` | `g f` | `show_in_finder` |
| Show Original |  | `g l` | `show_original` |
| Open in Terminal | `ctrl+`` `f4` | `!` | `open_terminal` |
| Copy Path | `cmd+alt+c` | `c p` | `copy_path` |
| Copy Name |  | `c n` | `copy_name` |
| Pin to Sidebar | `cmd+ctrl+t` | `m` | `pin_folder` |
| Open Context Menu | `ctrl+return` |  | `show_menu` |

## Edit

| Command | Shortcuts | Also with `keys = "vim"` | Name in config.toml |
| --- | --- | --- | --- |
| Copy | `cmd+c` | `y` | `copy_files` |
| Cut | `cmd+x` | `x` | `cut_files` |
| Paste | `cmd+v` | `p` | `paste` |
| Move Item Here | `cmd+alt+v` | `P` | `move_here` |
| Copy to Other Pane | `f6` | `c o` | `copy_to_other` |
| Move to Other Pane | `shift+f6` | `c O` | `move_to_other` |
| Duplicate | `cmd+d` | `c c` | `duplicate` |
| Make Alias | `cmd+ctrl+a` | `c l` | `make_alias` |
| Create Symbolic Link |  | `c L` | `make_link` |
| Rename | `cmd+r` `f2` | `r` | `rename` |
| Rename Multiple Items | `cmd+shift+r` `shift+f2` | `c r` | `rename_many` |
| New Folder | `cmd+shift+n` | `a` | `new_folder` |
| New Folder with Selection | `cmd+ctrl+n` | `c a` | `folder_with_selection` |
| New File | `cmd+alt+n` | `A` | `new_file` |
| Compress | `cmd+alt+z` | `c z` | `compress` |
| Compress As… |  | `c Z` | `compress_as` |
| Extract Here | `cmd+alt+x` | `c x` | `extract` |
| Extract To… |  | `c X` | `extract_to` |
| Edit Tags… |  | `c t` | `edit_tags` |
| Move to Trash | `cmd+backspace` | `d d` | `trash` |
| Put Back |  | `d p` | `put_back` |
| Empty Trash… | `cmd+shift+backspace` | `d E` | `empty_trash` |
| Delete Permanently | `cmd+alt+backspace` | `d D` | `delete_for_good` |
| Undo | `cmd+z` | `u` | `undo` |
| Redo | `cmd+shift+z` | `U` `ctrl+r` | `redo` |
| Stop Current Operation | `cmd+.` |  | `stop_change` |
| Pause or Resume Operation | `cmd+alt+.` |  | `pause_change` |

## App

| Command | Shortcuts | Also with `keys = "vim"` | Name in config.toml |
| --- | --- | --- | --- |
| Command Palette | `cmd+shift+p` |  | `command_palette` |
| Keyboard Shortcuts | `cmd+/` `f1` | `?` | `show_keys` |
| Settings… | `cmd+,` |  | `open_settings` |
| Open Settings File | `cmd+alt+,` |  | `open_settings_file` |
| About Theke |  |  | `about` |
| Quit Theke | `cmd+q` |  | `quit` |
