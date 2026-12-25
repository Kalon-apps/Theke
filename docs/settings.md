# Settings

`Cmd+,` opens Settings. The window writes to `~/.config/theke/config.toml` and leaves everything else in the file unchanged, including your comments. The file is optional and only needs what you want to change. It is read again as soon as you save it. If there is a mistake in it, nothing changes, and the status bar shows the line. `theke --check` checks the file without opening a window. `Cmd+Alt+,` opens the file, and creates one with every setting if there is none.

This page is made by `scripts/make-docs.sh` from the table in `SettingsTable.swift`.

## [general]

General behavior.

| Name | Default | Accepts | What it does |
| --- | --- | --- | --- |
| `start_in` | `"home"` | "home", "last" or a folder | what new windows open; "last" restores the tabs of the last window |
| `keys` | `"normal"` | "normal" or "vim" | shortcut style; normal: typing letters finds files; vim: letters are commands, as in Vim |
| `typing` | `"filter"` | "filter" or "search" or "jump" | what typing letters does with keys = "normal": filter this folder, search its subfolders, or jump to the first name that starts with them |
| `single_click` | `false` | true or false | open with a single click instead of a double-click |
| `double_click` | `"here"` | "here" or "tab" | a double-click opens a folder here or in a new tab |
| `return_key` | `"open"` | "open" or "rename" | what Return does: open the file, or rename it as in Finder (needs file_changes) |
| `file_changes` | `false` | true or false | allow file changes: copy, move, rename, Trash, undo; when off, files are read-only |
| `ask_before_trash` | `false` | true or false | ask before moving items to the Trash |
| `recent_places` | `true` | true or false | remember recent folders and files; turning it off also clears them |
| `new_tab_in_front` | `true` | true or false | switch to new tabs when they open |
| `terminal` | `"Terminal"` | the name of an app | the app used by "Open in Terminal" |
| `terminal_command` | `[]` | a list of words | custom command for terminals that need one, such as ["/opt/homebrew/bin/kitty", "--directory", "{folder}"]; used instead of terminal |

## [look]

Appearance.

| Name | Default | Accepts | What it does |
| --- | --- | --- | --- |
| `appearance` | `"auto"` | "auto" or "light" or "dark" | light or dark; auto follows macOS |
| `palette` | `"auto"` | "auto", "theke" or the name of a theme | color theme; auto: the colors of Kalon if it is installed, otherwise those of Theke; or "ayu", "catppuccin", "dracula", "eldritch", "gruvbox", "kanagawa", "noctalia", "nord", "rose-pine", "tokyo-night"; or the name of a file in the folder palettes next to config.toml, without .json |
| `accent` | `""` | a color such as "#8fb8a8" | accent color, also for folders and the selection; empty uses the one of the theme |
| `font` | `""` | the name of a font | empty uses the system font |
| `font_size` | `13` | a number from 9 to 24 | font size in points |
| `mono_font` | `""` | the name of a font | monospaced font for text previews; empty uses the one of macOS |
| `icons` | `"simple"` | "simple" or "system" | simple: icons in the theme colors; system: the icons of macOS |
| `corner_radius` | `10` | a number from 0 to 24 | corner radius of the panels; 0 is square |
| `spacing` | `8` | a number from 0 to 24 | space around the files, in points |
| `transparency` | `0` | a number from 0 to 60 | transparency of the window around the files, in percent |
| `tabs_always` | `true` | true or false | show the tab bar even with one tab |
| `status_line` | `true` | true or false | show the status bar |
| `path_in_full` | `false` | true or false | show the full path from the disk instead of from Home |
| `motion` | `true` | true or false | animations: dialogs and lists fade in briefly; always off when macOS is set to reduce motion |

## [list]

List view.

| Name | Default | Accepts | What it does |
| --- | --- | --- | --- |
| `view` | `"list"` | "list" or "columns" or "grid" | default view |
| `row_height` | `32` | a number from 18 to 80 | row height in points |
| `icon_size` | `18` | a number from 10 to 64 | icon size in points |
| `columns` | `["kind", "size", "changed"]` | a list out of "kind", "size", "changed", "created", "added", "items", "tags", "permissions", "owner" | visible columns, in this order |
| `kind_width` | `110` | a number from 40 to 600 | width of the column Kind, in points |
| `size_width` | `80` | a number from 40 to 600 | width of the column Size, in points |
| `changed_width` | `130` | a number from 40 to 600 | width of the column Date Modified, in points |
| `created_width` | `130` | a number from 40 to 600 | width of the column Date Created, in points |
| `added_width` | `130` | a number from 40 to 600 | width of the column Date Added, in points |
| `items_width` | `70` | a number from 40 to 600 | width of the column Items, in points |
| `tags_width` | `130` | a number from 40 to 600 | width of the column Tags, in points |
| `permissions_width` | `100` | a number from 40 to 600 | width of the column Permissions, in points |
| `owner_width` | `100` | a number from 40 to 600 | width of the column Owner, in points |
| `sort` | `"name"` | "name" or "kind" or "size" or "changed" or "created" or "added" | sort by |
| `reverse` | `false` | true or false | reverse the sort order |
| `group` | `"none"` | "none" or "kind" or "changed" or "size" | group items in list and grid view by kind, date modified or size |
| `folders_first` | `true` | true or false | show folders first |
| `hidden_last` | `false` | true or false | show hidden files last |
| `show_hidden` | `false` | true or false | show hidden files |
| `remember_per_folder` | `false` | true or false | remember view, sort order and groups for each folder |
| `long_names` | `"middle"` | "middle" or "end" | where long names are truncated |
| `dates` | `"friendly"` | "friendly" or "iso" or "relative" | date format: "Yesterday 19:34", "2026-12-03 19:34" or "3 weeks ago" |
| `clock` | `"24h"` | "24h" or "12h" | time format: "19:34" or "7:34 pm" |
| `sizes` | `"decimal"` | "decimal" or "binary" | size units: 1 MB is 1000 KB, as in macOS, or 1 MiB is 1024 KiB |
| `pictures` | `false` | true or false | show thumbnails of images, movies and PDFs instead of icons |

## [grid]

Grid view.

| Name | Default | Accepts | What it does |
| --- | --- | --- | --- |
| `size` | `72` | a number from 32 to 256 | thumbnail size in points; "Zoom In" and "Zoom Out" change it |

## [columns]

Column view.

| Name | Default | Accepts | What it does |
| --- | --- | --- | --- |
| `width` | `220` | a number from 120 to 800 | column width in points; approximate, because the columns fill the window |
| `row_height` | `29` | a number from 18 to 80 | row height in points |
| `show_parents` | `true` | true or false | also show the parent folders |

## [sidebar]

Sidebar.

| Name | Default | Accepts | What it does |
| --- | --- | --- | --- |
| `show` | `true` | true or false | show the sidebar |
| `width` | `200` | a number from 140 to 400 | sidebar width in points |
| `places` | `["home", "desktop", "documents", "downloads", "pictures", "trash"]` | a list of folders | "home", "desktop", "documents", "downloads", "pictures", "music", "movies", "applications", "icloud", "trash" or any folder path |
| `disks` | `true` | true or false | show the disks |
| `disk_images` | `"folded"` | "folded" or "all" or "none" | mounted disk images, such as installers: several folded into one row, all of them, or none |

## [preview]

Preview.

| Name | Default | Accepts | What it does |
| --- | --- | --- | --- |
| `show` | `true` | true or false | show the preview when the window is wide enough |
| `width` | `290` | a number from 200 to 800 | preview width in points |
| `side` | `"right"` | "right" or "left" | position beside the files |
| `text` | `true` | true or false | show the contents of text files |
| `pictures` | `true` | true or false | show thumbnails |

## [search]

Search.

| Name | Default | Accepts | What it does |
| --- | --- | --- | --- |
| `limit` | `10000` | a number from 100 to 100000 | maximum number of search results |

## [keys]

See [keys.md](keys.md).

## [colors]

Colors are written as `"#d8b4a0"`. Those under `[colors]` always apply, those under `[colors.light]` and `[colors.dark]` only then. `~/.config/theke/colors.toml` has the same names without the word `[colors]`; it is meant for apps such as Kalon that create colors from the wallpaper. `config.toml` takes precedence.

| Name | Dark | Light | Used for |
| --- | --- | --- | --- |
| `window` | `#1f1d24` | `#ece6e2` | background of the sidebar and the toolbar |
| `panel` | `#17151b` | `#fbf9f7` | background of the files |
| `field` | `#2b2831` | `#e3dbd5` | background of the path, the search field, the current tab and text previews |
| `line` | `#37333e` | `#d9d0c9` | separators, and the free part of a disk's bar |
| `text` | `#e8e3ea` | `#26201d` | file names and other text |
| `muted` | `#9a93a1` | `#6b5f56` | secondary text |
| `accent` | `#d8b4a0` | `#8f5138` | accent color: the current location and view, and the frame around the marked item |
| `on_accent` | `#2f1c12` | `#fff8f4` | text and icons on the accent color |
| `selection` | `#4a3a35` | `#eed9cd` | background of selected files |
| `on_selection` | `#f6ece7` | `#2c1a11` | text on selected files |
| `folder` | `#d8b4a0` | `#a9634a` | folder icons |
| `file` | `#b9b1c0` | `#a99c92` | file icons |
| `warning` | `#f0968a` | `#a8321f` | errors, and disks that are nearly full |
