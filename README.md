# Theke

A small, quick file manager for macOS that you use from the keyboard, or with the mouse. *Theke* is Greek for a
case in which things are kept.

It is made after [Luciole](https://github.com/noctalia-dev/luciole), the file manager of Noctalia on Linux: one calm
window, every key and colour yours, nothing in the way.

- **Starts at once** and shows a folder with 100,000 files in less than a third of a second.
- **List or columns**, with a preview of pictures and texts beside them. `Space` shows a large one.
- **Letters are keys**, as in Vim: `j` `k` `h` `l`, `gg`, `G`, `gd` for Downloads. The arrows, `Return` and the usual
  Mac shortcuts work as well. `?` shows all of them.
- **Filters** the folder with `/` and **searches** everything below it with `F`.
- **Settings in one text file** that is read again as you save it. A mistake changes nothing, and the program says in
  which line it is.
- **Colours** of its own for light and dark, or the colours of your wallpaper through Kalon.

As it comes, it can only show files, and drag or copy them to other programs.

## Changing files

`file_changes = true` under `[general]` in the settings lets it copy, move, rename and delete. This part is new, so it
is switched off until you want it.

- `y` or `⌘C` copies, `x` or `⌘X` cuts, `p` or `⌘V` pastes. `r` renames in the row, `a` makes a folder, `dd` moves to the
  Trash. Files can be dragged: to another folder of the same disk they move, to another disk they are copied; `⌥` copies,
  `⌘` moves.
- **`u` undoes, `U` does it again,** also after the program was closed. If a file has changed since, undo leaves it alone
  and says so; the next `u` goes on with what came before. To take something back out of the Trash, macOS wants the
  program to have Full Disk Access (System Settings, Privacy & Security). Without it, undo can't bring back what was
  trashed or replaced; you can drag it out of the Trash in the Finder.
- **Nothing is ever written over.** If a name is taken, it asks. What is replaced goes to the Trash.
- A copy has its name only when it is whole. If another program saves a file while it is being replaced, its version
  stays and the copy is taken back. A move to another disk compares the copy with the original, byte by byte,
  before the original goes.
- Every step is noted before it is done. After a crash or a power cut, the next start puts things in order, and looks
  whether the last copies are whole.
- Only `dD` deletes for good, and it asks every time.

What it doesn't keep: special access lists (ACLs) and an icon you gave to a file yourself, when it goes to another disk;
and on disks for Windows and cameras (exFAT, FAT) who may read or open a file, since those have no place for it.

## Install

You need macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`).

```sh
make app        # builds .build/Theke.app, for the kind of processor this Mac has
```

To use it from the Terminal, too, add this to `~/.zshrc`, with the folder in which you keep it:

```sh
theke() { open -a "$HOME/Theke/.build/Theke.app" "${@:-$HOME}"; }
```

Try it on a small made-up Home folder first, if you like:

```sh
scripts/make-demo-home.sh /tmp/theke-home
HOME=/tmp/theke-home .build/Theke.app/Contents/MacOS/theke
```

macOS asks once before the program may show Desktop, Documents, Downloads or another disk. That happens when you go
there, never because the cursor passes by. The Trash is only shown to programs with
Full Disk Access.

## First steps

| | |
| --- | --- |
| `j` `k` or `↓` `↑` | move |
| `l` `h` or `→` `←` | into a folder, out again |
| `Return` | open |
| `Space` | a large preview |
| `/` and `F` | filter this folder, search below it |
| `s` or `v` | select one by one, or while moving |
| `t`, `⌘W`, `gt` | new tab, close it, next tab |
| `zl` `zc` | list, columns |
| `m` | pin a folder in the sidebar |
| `?` | all keys |

If you prefer to type a name to find a file, write `typing = "filter"` under `[general]` in the settings; letters then
filter at once, and everything else is done with the arrows and `⌘` keys.

## Settings

`⌘,` opens `~/.config/theke/config.toml` and makes it if it isn't there, with every setting in it, switched off.

```toml
[list]
row_height = 28
columns = ["size", "changed"]

[keys]
go_downloads = ["g d", "cmd+1"]

[colors]
accent = "#8fb8a8"
```

All of them: [settings](docs/settings.md), [keys](docs/keys.md). `theke --check` reads the files and says what is wrong.

## Colours from Kalon

Copy the two files in [`kalon`](kalon) to `~/.config/kalon/themes` and choose Theke among Kalon's themes. If you have an
`apps.toml` there already, add the lines to it.

## For developers

`make test` runs the tests; they work only in folders they make themselves. `make docs` writes the two pages from the
lists in the program, `make measure` measures it ([results](docs/performance.md)). `Sources/BrowserCore` has everything
without windows, `Sources/Browser` the windows. The name of the program stands in `Product.swift` only.

    browser --snapshot picture.png 1000 640 --folder ~/Downloads --press "j j z c" --dark

draws the window into a picture without showing it (`swift build`; the program that `make app` builds can't).

MIT licence. Parts come from Thyra, see [NOTICE](NOTICE).
