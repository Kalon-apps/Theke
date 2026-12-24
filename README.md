<img src="assets/theke-app-icon.svg" width="128" alt="">

# Theke

A small, quick file manager for macOS that you use from the keyboard, or with the mouse. *Theke* (Θήκη) is
Greek for a case, box or chest to put things in.

It is made after [Luciole](https://github.com/noctalia-dev/luciole), the file manager of Noctalia on Linux: one calm
window, every key and colour yours, nothing in the way.

- **Starts at once** and shows a folder with 100,000 files in less than a third of a second.
- **List, columns or a grid** of small pictures, with a preview of pictures and texts beside them. `Space` shows a large
  one. `F3` puts two folders side by side.
  In the list, `⌘→` or the small arrow opens a folder in its place, and `⌘←` closes it.
- **Type the beginning of a name** and press `Return`: the folder shows only what fits, and the first one that starts
  that way opens. `⌘⇧F` searches everything below the folder. It also looks inside texts, and for kind,
  date, size and tag: choose them above the finds, or type `kind:pdf changed:week size:>10mb in:"two words"`.
- **Places you pin**: drag a folder into the sidebar, and drag the pins into the order you like. With `remember_per_folder` each folder keeps the
  view, order and grouping chosen in it.
- **The keys you know**: `⌘C`, `⌘X`, `⌘V`, `⌘T`, `⌘W`, `⌘R` to rename. `⌘⇧P` finds every command, and shows its keys.
- **Vim keys** for those who want them: `keys = "vim"` in the settings.
- **Settings in a calm window**, and all of them in one text file that is read again as you save it. A mistake changes
  nothing, and the program says in
  which line it is.
- **Commands of your own** in `~/.config/theke/commands.toml`, in the list of commands, the menu under “More” and on keys. A program is started
  directly, without a shell, so no name of a file can turn into a command:

  ```toml
  [shrink]
  name = "Make smaller"
  run = ["~/bin/shrink", "--into", "{folder}", "{files}"]   # or "{file}" for exactly one
  key = "cmd+shift+y"                                       # if you like
  ```
- **Colours** of its own for light and dark, or the colours of your wallpaper through Kalon.

As it comes, it can only show files, and drag or copy them to other programs.

## Changing files

“Theke may change files” in the settings (`file_changes = true` under `[general]`) lets it copy, move, rename and
delete. This part is new, so it
is switched off until you want it.

- `⌘C` copies, `⌘X` cuts, `⌘V` pastes. `⌘R` renames in the row, `⇧⌘N` makes a folder, `⌘⌫` moves to the Trash, from
  where things can be put back. Files can be dragged: to another folder of the same disk they move, to another disk they
  are copied; `⌥` copies, `⌘` moves. A folder springs open when you hold them over it.
- `⌥⌘Z` packs what is selected into a zip (or tar.gz, tar.xz, tar), `⌥⌘X` unpacks zip, tar, 7z, rar and whatever else
  macOS can read, also with a password. Names and links in an archive can never lead out of the folder it is unpacked to.
- Several files at once can be renamed with a preview of every new name, put into a new folder, tagged, or locked. The
  right-click menu, the menu bar and `⌘⇧P` have everything, each with its key.
- **`⌘Z` undoes, `⇧⌘Z` does it again,** also after the program was closed. It looks at all files of a change first: if one of
  them has changed since, or can't go back, none is touched and it says which one; the next `⌘Z` goes on with what came
  before. To take something back out of the Trash, macOS wants the
  program to have Full Disk Access (System Settings, Privacy & Security). Without it, `⌘Z` can't turn back a change that
  put something there (trashing, replacing, merging folders by moving), and `⇧⌘Z` can't bring back a copy or a new
  folder that `⌘Z` took away. You can always drag things out of the Trash in the Finder.
- **Nothing is ever written over.** If a name is taken, it asks. What is replaced goes to the Trash.
- A copy has its name only when it is whole. If another program saves a file while it is being replaced, its version
  stays and the copy is taken back. A move to another disk compares the copy with the original, byte by byte,
  before the original goes. If the disk is pulled out on the way, the original is still there.
  Only what a program writes into a file at the very moment it is removed can't be saved.
- `⌘V` with a picture or a text on the clipboard makes a file of it, named after the day and the time.
- Things that are not files yet can be dropped as well: an attachment out of a mail, a photo, a picture out of a browser, a piece of text.
- A new file can begin as a template: put files into `~/.config/theke/templates/`, and “New empty file” offers them.
- Folders open when something is held over them (Space: at once), and you are back where you were if you drop elsewhere.
- A long copy says how fast it goes and how long it will take, can be paused (`⌥⌘.`) and stopped (`⌘.`), and those that wait can each be
  stopped by itself.
- What you unselect is left alone: a key acts only on what is selected.
- Every step is noted before it is done. After a crash or a power cut, the next start puts things in order, and looks
  whether the last copies are whole. An item that was on its way is then where it was or where it was going, never in
  half, and the change can be undone. If the disk has lost more of the notes than it should, perhaps less can be undone,
  but nothing is removed for that reason: what was replaced is in the Trash or beside the new one, and what you have
  changed since stays as it is. What a file held that another program had not saved yet, nobody can bring back.
- Three things delete for good, and they ask every time, with an answer of its own (`y`): `⌥⌘⌫`, `⌘⌫` in the Trash itself, and emptying the Trash.

What a copy doesn't keep: special access lists (ACLs), hard links (each becomes a file of its own), and on another
disk also an icon you gave to a file yourself. The copy of a locked file isn't locked. A zip has no room for dates before
1970 or after 2106.
Disks for Windows and cameras (exFAT, FAT) have no place for who may read or open a file. Neither they nor
older Mac disks (Mac OS Extended) can exchange two files in one step, so there you can keep both or skip, but not replace.
Some network disks can't refuse a name that another program takes at the same instant. There Theke holds the name first
and looks again right before it uses it; what is written in the very moment between can't be saved.
On macOS 26, files with accented names on an exFAT disk sometimes can't be deleted, by no program.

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
| letters | type a name; `Return` opens it, `Esc` takes it back |
| `↓` `↑` | move |
| `→` `←` | into a folder, out again |
| `Return` | open |
| `Space` | a large preview |
| `⌘⇧F` | search below this folder |
| `⇧↓` `⇧↑`, `⌘` click | select while moving, or one by one |
| `⌘T` `⌘W` `⌘1` to `⌘9` | new tab, close it, go to one |
| `⇧⌘1` `⇧⌘2` `⌥⌘3` | list, columns, grid; `⌘+` and `⌘-` make it bigger and smaller |
| `F3`, then `Tab` | two folders side by side, go to the other one |
| `⌃⌘R` | the folders you were in lately |
| `⌃⌘T` | pin a folder in the sidebar |
| `⌘⇧P` | all commands |
| `⌘/` | all keys |

With `keys = "vim"` under `[general]` in the settings, letters are keys: `j` `k` `h` `l`, `gg`, `G`, `/` to filter,
`y` and `p` to
copy and paste, `dd` for the Trash, `gd` for Downloads. Everything in the table still works. [All keys](docs/keys.md).

## Settings

`⌘,` opens a window with everything that can be set, and a search. What you change there is written into
`~/.config/theke/config.toml`, and the rest of that file stays as it is. You can write in it yourself, too: `⌥⌘,` opens
it, and makes it if it isn't there, with every setting in it, switched off.

```toml
[list]
row_height = 28
columns = ["size", "changed"]

[keys]
go_downloads = ["cmd+j"]

[colors]
accent = "#8fb8a8"
```

All of them: [settings](docs/settings.md), [keys](docs/keys.md). `theke --check` reads the files and says what is wrong.

## Colours from Kalon

If Kalon is there, its colours are worn by themselves, and they change with it. Settings, Colours has other palettes and an
accent of your own; palettes made for Kalon or Noctalia can be put into `~/.config/theke/palettes`.

To choose every colour that is taken from Kalon, copy the two files in [`kalon`](kalon) to `~/.config/kalon/themes` and
choose Theke among Kalon's themes. If you have an `apps.toml` there already, add the lines to it.

## For developers

`make test` runs the tests; they work only in folders they make themselves, and make no sound. `make docs` writes the two pages from the
lists in the program, `make measure` measures it ([results](docs/performance.md)). `Sources/BrowserCore` has everything
without windows, `Sources/Browser` the windows. The name of the program stands in `Product.swift` only.

    browser --snapshot picture.png 1000 640 --folder ~/Downloads --press "down down cmd+shift+2" --dark

draws the window into a picture without showing it (`swift build`; the program that `make app` builds can't).

MIT licence. Parts come from Thyra, see [NOTICE](NOTICE).
