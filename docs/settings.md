# Settings

`Cmd+,` opens a window for them. It writes into `~/.config/theke/config.toml` and leaves everything else in the file as it is, also your comments. The file is not needed, and it only has to name what you want different. It is read again as soon as you save it. If there is a mistake in it, nothing changes, and the line at the bottom of the window says where it is. `theke --check` checks the file without opening a window. `Cmd+Alt+,` opens it, and makes one with every setting in it if there is none.

This page is made by `scripts/make-docs.sh` from the table in `SettingsTable.swift`.

## [general]

How the program behaves.

| Name | Usual value | It can be | What it does |
| --- | --- | --- | --- |
| `start_in` | `"home"` | "home", "last" or a folder | where a new window begins; "last" opens the tabs of the last window again |
| `keys` | `"normal"` | "normal" or "vim" | normal: letters type a name, everything else is done with arrows and Cmd; vim: letters are keys as well, as in Vim |
| `typing` | `"filter"` | "filter" or "search" or "jump" | with normal keys, what typing a name does: filter this folder, search below it, or jump to the first name that begins so |
| `single_click` | `false` | true or false | open with one click instead of two |
| `double_click` | `"here"` | "here" or "tab" | where a double click opens a folder: here or in a new tab |
| `return_key` | `"open"` | "open" or "rename" | what Return does with a file: open it, or change its name as in the Finder; that needs file_changes |
| `file_changes` | `false` | true or false | let the program change files: copy, move, rename, Trash, undo; when off it can only show them |
| `ask_before_trash` | `false` | true or false | ask before something goes to the Trash |
| `recent_places` | `true` | true or false | keep the folders you have been in, for "Recent places"; off also forgets them |
| `new_tab_in_front` | `true` | true or false | go to a folder that is opened in a new tab |
| `terminal` | `"Terminal"` | the name of a program | the terminal for "Terminal here", by its name |
| `terminal_command` | `[]` | a list of words | for terminals that need a command, such as ["/opt/homebrew/bin/kitty", "--directory", "{folder}"]; wins over terminal |

## [look]

How it looks.

| Name | Usual value | It can be | What it does |
| --- | --- | --- | --- |
| `appearance` | `"auto"` | "auto" or "light" or "dark" | auto follows macOS |
| `palette` | `"auto"` | "auto", "theke" or the name of a palette | auto: the colours of Kalon if it is there, or else Theke's own; or "ayu", "catppuccin", "dracula", "eldritch", "gruvbox", "kanagawa", "noctalia", "nord", "rose-pine", "tokyo-night"; or the name of a file in palettes beside config.toml, without .json |
| `accent` | `""` | a colour such as "#8fb8a8" | another accent for any palette, also for folders and what is selected; empty means its own |
| `font` | `""` | the name of a font | empty means the font of macOS |
| `font_size` | `13` | a number from 9 to 24 | in points |
| `mono_font` | `""` | the name of a font | for the preview of texts; empty means the one of macOS |
| `icons` | `"simple"` | "simple" or "system" | simple icons in your colours, or the icons of macOS |
| `corner_radius` | `10` | a number from 0 to 24 | how round the panels are; 0 is square |
| `spacing` | `8` | a number from 0 to 24 | the space around the panel with the files, in points |
| `transparency` | `0` | a number from 0 to 60 | how much of what is behind shines through the window around the files, in percent |
| `tabs_always` | `true` | true or false | show the row of tabs even with one tab |
| `status_line` | `true` | true or false | show the line at the bottom |
| `path_in_full` | `false` | true or false | show the whole path from the disk on, not from Home |
| `motion` | `true` | true or false | questions and lists fade in, for an eighth of a second; never when macOS is set to reduce motion |

## [list]

The list of files.

| Name | Usual value | It can be | What it does |
| --- | --- | --- | --- |
| `view` | `"list"` | "list" or "columns" or "grid" | how a new window shows folders |
| `row_height` | `32` | a number from 18 to 80 | in points |
| `icon_size` | `18` | a number from 10 to 64 | in points |
| `columns` | `["kind", "size", "changed"]` | a list out of "kind", "size", "changed", "created", "added", "items", "tags", "permissions", "owner" | what stands beside the name, in this order |
| `kind_width` | `110` | a number from 40 to 600 | of the column, in points |
| `size_width` | `80` | a number from 40 to 600 | of the column, in points |
| `changed_width` | `130` | a number from 40 to 600 | of the column, in points |
| `created_width` | `130` | a number from 40 to 600 | of the column, in points |
| `added_width` | `130` | a number from 40 to 600 | of the column, in points |
| `items_width` | `70` | a number from 40 to 600 | of the column, in points |
| `tags_width` | `130` | a number from 40 to 600 | of the column, in points |
| `permissions_width` | `100` | a number from 40 to 600 | of the column, in points |
| `owner_width` | `100` | a number from 40 to 600 | of the column, in points |
| `sort` | `"name"` | "name" or "kind" or "size" or "changed" or "created" or "added" | the usual order |
| `reverse` | `false` | true or false | turn the order around |
| `group` | `"none"` | "none" or "kind" or "changed" or "size" | headings in list and grid: by kind, by date changed or by size |
| `folders_first` | `true` | true or false | folders before files |
| `hidden_last` | `false` | true or false | hidden files after all others |
| `show_hidden` | `false` | true or false | show hidden files |
| `remember_per_folder` | `false` | true or false | each folder keeps the view, order and grouping chosen in it |
| `long_names` | `"middle"` | "middle" or "end" | where a name that is too long is cut |
| `dates` | `"friendly"` | "friendly" or "iso" or "relative" | "Yesterday 19:34", "2026-12-03 19:34" or "3 weeks ago" |
| `clock` | `"24h"` | "24h" or "12h" | "19:34" or "7:34 pm" |
| `sizes` | `"decimal"` | "decimal" or "binary" | 1 MB as 1000 KB, as macOS counts, or 1 MiB as 1024 KiB |
| `pictures` | `false` | true or false | show small pictures of images, films and PDFs instead of their icons |

## [grid]

The grid of pictures.

| Name | Usual value | It can be | What it does |
| --- | --- | --- | --- |
| `size` | `72` | a number from 32 to 256 | of the pictures, in points; "Bigger" and "Smaller" change it |

## [columns]

Folders side by side.

| Name | Usual value | It can be | What it does |
| --- | --- | --- | --- |
| `width` | `220` | a number from 120 to 800 | of each column, in points; they are made to fill the window, so it is about this |
| `row_height` | `29` | a number from 18 to 80 | in points |
| `show_parents` | `true` | true or false | begin with the folders above the one you are in |

## [sidebar]

Places at the left.

| Name | Usual value | It can be | What it does |
| --- | --- | --- | --- |
| `show` | `true` | true or false | show the sidebar |
| `width` | `200` | a number from 140 to 400 | in points |
| `places` | `["home", "desktop", "documents", "downloads", "pictures", "trash"]` | a list of folders | "home", "desktop", "documents", "downloads", "pictures", "music", "movies", "applications", "icloud", "trash" or any path |
| `disks` | `true` | true or false | show the disks |
| `disk_images` | `"folded"` | "folded" or "all" or "none" | mounted disk images such as installers: several folded into one row, all of them, or none |

## [preview]

The preview beside the files.

| Name | Usual value | It can be | What it does |
| --- | --- | --- | --- |
| `show` | `true` | true or false | show the preview when there is room |
| `width` | `290` | a number from 200 to 800 | in points |
| `side` | `"right"` | "right" or "left" | of the files on which it stands |
| `text` | `true` | true or false | show the beginning of texts |
| `pictures` | `true` | true or false | show small pictures of files |

## [search]

Finding names below a folder.

| Name | Usual value | It can be | What it does |
| --- | --- | --- | --- |
| `limit` | `10000` | a number from 100 to 100000 | a search stops after this many finds |

## [keys]

See [keys.md](keys.md).

## [colors]

Colours are written as `"#d8b4a0"`. Those under `[colors]` count always, those under `[colors.light]` and `[colors.dark]` only then. `~/.config/theke/colors.toml` has the same names without the word `[colors]`; it is meant for programs such as Kalon that write colours from the wallpaper. What you write in `config.toml` wins over it.

| Name | Dark | Light | Where |
| --- | --- | --- | --- |
| `window` | `#1f1d24` | `#ece6e2` | behind the sidebar and the top row |
| `panel` | `#17151b` | `#fbf9f7` | behind the files |
| `field` | `#2b2831` | `#e3dbd5` | behind the path, the search, the tab in front and the preview of a text |
| `line` | `#37333e` | `#d9d0c9` | thin lines, and the empty part of a disk's bar |
| `text` | `#e8e3ea` | `#26201d` | names |
| `muted` | `#9a93a1` | `#6b5f56` | everything less important than a name |
| `accent` | `#d8b4a0` | `#8f5138` | where you are: the place, the view, the frame around the cursor |
| `on_accent` | `#2f1c12` | `#fff8f4` | text and icons on the accent |
| `selection` | `#4a3a35` | `#eed9cd` | behind selected files |
| `on_selection` | `#f6ece7` | `#2c1a11` | text on selected files |
| `folder` | `#d8b4a0` | `#a9634a` | folder icons |
| `file` | `#b9b1c0` | `#a99c92` | file icons |
| `warning` | `#f0968a` | `#a8321f` | mistakes, and disks that are nearly full |
