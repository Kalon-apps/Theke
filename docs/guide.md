# Theke, the whole guide

A small, quick file manager for macOS that you use from the keyboard, or with the mouse. *Theke* (Θήκη) is
Greek for a case, box or chest to put things in.

It is made after [Luciole](https://github.com/noctalia-dev/luciole), the file manager of Noctalia on Linux: one calm
window, every shortcut and color yours, nothing in the way.

- **Starts at once** and shows a folder with 100,000 files in less than a third of a second.
- **List, column and grid view**, with a preview of images and texts beside the files. `Space` opens Quick Look.
  `F3` turns on Split View, with two folders side by side.
  In the list, `Cmd + Right Arrow` or the small arrow expands a folder in place, and `Cmd + Left Arrow` collapses it.
- **Type the beginning of a name** and press `Return`: the folder shows only the matching items, and the first one that starts
  that way opens. `Shift + Cmd + F` searches the subfolders, too. It also searches the contents of texts, and filters by kind,
  date, size and tag: choose them above the results, or type `kind:pdf changed:week size:>10mb in:"two words"`.
- **Pinned folders**: drag a folder into the sidebar, and drag the pins into the order you like. With “Remember View for
  Each Folder”, every folder keeps its own view, sort order and groups.
- **The shortcuts you know**: `Cmd + C`, `Cmd + X`, `Cmd + V`, `Cmd + T`, `Cmd + W`, and `Cmd + R` to rename.
  `Shift + Cmd + P` opens the Command Palette, which finds every command and shows its shortcut.
- **Vim shortcuts** for those who want them: choose Vim as the Shortcut Style in Settings.
- **Settings in a calm window**, and all of them in one text file that is read again as you save it. A mistake changes
  nothing, and the status bar shows the line.
- **Custom commands** in `~/.config/theke/commands.toml`, shown in the Command Palette and in the menu under “More”, also with shortcuts. A program is started
  directly, without a shell, so no name of a file can turn into a command:

  ```toml
  [shrink]
  name = "Make smaller"
  run = ["~/bin/shrink", "--into", "{folder}", "{files}"]   # or "{file}" for exactly one
  key = "cmd+shift+y"                                       # if you like
  ```
- **Color themes** for light and dark, or the colors of your wallpaper through Kalon.

By default, it can only show files, and drag or copy them to other apps.

## Changing files

“Allow File Changes” in Settings, under General (`file_changes = true` under `[general]`), lets it copy, move, rename
and delete. It is off by default because it is new.

- `Cmd + C` copies, `Cmd + X` cuts, `Cmd + V` pastes. `Cmd + R` renames, `Shift + Cmd + N` creates a folder,
  `Cmd + Backspace` moves to the Trash, from where items can be put back. Files can be dragged: to another folder of the
  same disk they move, to another disk they are copied; hold `Option` to copy, `Cmd` to move. A folder springs open when
  you hold them over it.
- `Option + Cmd + Z` compresses the selection into a zip (or tar.gz, tar.xz, tar), `Option + Cmd + X` extracts zip, tar, 7z, rar and whatever else
  macOS can read, a zip also with a password. Names and links in an archive can never lead out of the folder it is extracted to.
  Of a file that is in a tar more than once, because the tar was updated, you see the newest version. It also gets the name when it is extracted;
  the older ones are kept beside it with a number, such as “plan 2.txt”.
- Several files at once can be renamed with a preview of every new name, put into a new folder, tagged, or locked. The
  right-click menu, the menu bar and the Command Palette have everything, each with its shortcut. The right-click menu has the
  font, colors and corners of the window; the services of other programs are in it, too.
- **`Cmd + Z` undoes, `Shift + Cmd + Z` redoes,** also after the program was closed. It looks at all files of a change first: if one of
  them has changed since, or can't go back, none is touched and it says which one; the next `Cmd + Z` goes on with what came
  before. To take something back out of the Trash, macOS wants the
  program to have Full Disk Access (System Settings, Privacy & Security). Without it, `Cmd + Z` can't turn back a change that
  put something there (trashing, replacing, merging folders by moving), and `Shift + Cmd + Z` can't bring back a copy or a new
  folder that `Cmd + Z` took away. You can always drag things out of the Trash in Finder.
- **Nothing is ever written over.** If a name is taken, it asks. What is replaced goes to the Trash.
- A copy has its name only when it is whole. If another program saves a file while it is being replaced, its version
  stays and the copy is taken back. A move to another disk compares the copy with the original, byte by byte,
  before the original goes. If the disk is pulled out on the way, the original is still there.
  Only what a program writes into a file at the very moment it is removed can't be saved.
- `Cmd + V` with a picture or a text on the clipboard makes a file of it, named after the day and the time.
- Things that are not files yet can be dropped as well: an attachment out of a mail, a photo, a picture out of a browser, a piece of text.
- A new file can begin as a template: put files into `~/.config/theke/templates/`, and “New File” offers them.
- Folders open when something is held over them (Space: at once), and you are back where you were if you drop elsewhere.
- A long copy says how fast it goes and how long it will take, can be paused (`Option + Cmd + Period`) and stopped (`Cmd + Period`), and those that wait can each be
  stopped by itself.
- What you deselect is left alone: a command acts only on the selection.
- Every step is noted before it is done. After a crash or a power cut, the next start puts things in order, and looks
  whether the last copies are whole. An item that was on its way is then where it was or where it was going, never in
  half, and the change can be undone. If the disk has lost more of the notes than it should, perhaps less can be undone,
  but nothing is removed for that reason: what was replaced is in the Trash or beside the new one, and what you have
  changed since stays as it is. What a file held that another program had not saved yet, nobody can bring back.
- **What is held can go, too, after one question:** folders that macOS protects (Music, Desktop …), locked items, and items in a
  read-only folder of yours. That works for moving, renaming, deleting and the Trash. `Cmd + Z` and Put Back bring them back with
  their protection and lock, and a moved item keeps them, as far as the other disk has a place for that. Your home folder, its Library as a whole, and what is a part of macOS stay.
- **What belongs to the administrator can go as well,** such as programs that an installer put into Applications. macOS then
  asks for the password in its own window, once for the change and only for those items. The password never reaches this program,
  and nothing stays behind that could use the rights again. Undo and Put Back ask once more. Such items can't go to another
  disk, only one at a time gets a new name, and for the Trash they need Full Disk Access (System Settings, Privacy & Security).
- Three commands delete permanently, and they ask every time, with a key of their own for yes (`Y`): Delete Permanently (`Option + Cmd + Backspace`), `Cmd + Backspace` in the Trash itself, and Empty Trash.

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

macOS asks once before the app may show Desktop, Documents, Downloads or another disk. That happens when you go
there, never because the cursor passes by. The Trash is only shown to apps with
Full Disk Access.

## First steps

| Shortcut | What it does |
| --- | --- |
| letters | filter the folder; `Return` opens the item, `Esc` clears the filter |
| `Down Arrow` `Up Arrow` | move down and up |
| `Right Arrow` `Left Arrow` | open the folder, go to the parent folder |
| `Return` | open |
| `Space` | Quick Look |
| `Shift + Cmd + F` | search the subfolders |
| `Shift + Down Arrow`, `Shift + Up Arrow`, `Cmd`-click | extend the selection, or select one by one |
| `Cmd + T`, `Cmd + W`, `Cmd + 1` to `Cmd + 9` | new tab, close tab, go to a tab |
| `Shift + Cmd + 1`, `Shift + Cmd + 2`, `Option + Cmd + 3` | list, columns, grid |
| `Cmd + Plus`, `Cmd + Minus` | zoom in, zoom out |
| `F3`, then `Tab` | Split View, switch to the other pane |
| `Ctrl + Cmd + R` | recent folders |
| `Ctrl + Cmd + T` | pin the folder to the sidebar |
| `Shift + Cmd + P` | Command Palette |
| `Cmd + Slash` | keyboard shortcuts |

With `keys = "vim"` under `[general]` in the settings file, letters are commands: `j` `k` `h` `l`, `gg`, `G`, `/` to filter,
`y` and `p` to
copy and paste, `dd` for the Trash, `gd` for Downloads. Everything in the table still works. [All shortcuts](keys.md).

## Settings

`Cmd + Comma` opens Settings, with a search. What you change there is written to
`~/.config/theke/config.toml`, and the rest of that file stays unchanged. You can edit it yourself, too:
`Option + Cmd + Comma` opens it, and creates it with every setting if there is none.

```toml
[list]
row_height = 28
columns = ["size", "changed"]

[keys]
go_downloads = ["cmd+j"]

[colors]
accent = "#8fb8a8"
```

All of them: [settings](settings.md), [keyboard shortcuts](keys.md). `theke --check` reads the files and says what is wrong.

## Colors from Kalon

If Kalon is installed, Theke uses its colors and changes with it. Settings has other color themes and your own accent
color under Colors; themes made for Kalon or Noctalia can be put into `~/.config/theke/palettes`.

To choose every color that is taken from Kalon, copy the two files in [`kalon`](../kalon) to `~/.config/kalon/themes` and
choose Theke among Kalon's themes. If you have an `apps.toml` there already, add the lines to it.

## For developers

`make test` runs the tests; they work only in folders they make themselves, and make no sound. `make test-disks` also uses small
made-up disks. Since macOS tells every program about each of them, which disturbs whoever is choosing a file, it runs only when
the last key or click was 5 minutes ago, and stops when you come back; `ANYWAY=1 make test-disks` runs it at any time. `make docs` writes the two pages from the
lists in the program, `make measure` measures it ([results](performance.md)). `Sources/BrowserCore` has everything
without windows, `Sources/Browser` the windows. The name of the program stands in `Product.swift` only.

    browser --snapshot picture.png 1000 640 --folder ~/Downloads --press "down down cmd+shift+2" --dark

draws the window into a picture without showing it (`swift build`; the program that `make app` builds can't).

MIT License. Parts come from Thyra, see [NOTICE](../NOTICE).
