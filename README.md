<img src="assets/theke-app-icon.svg" width="128" alt="">

# Theke

A quick file manager for the Mac, for the keyboard and for the mouse. *Theke* (θήκη) is Greek for a chest to keep things in.

<img src="docs/screenshot.jpg" width="820" alt="Pictures in the grid of Theke, with a preview beside them">

- A folder with 100,000 files is there in under a third of a second
- Type the beginning of a name and press Return
- Undo works for files too, even after a restart, and nothing is ever written over
- Rename many files at once and see every new name first
- The Mac shortcuts you know, or Vim if you prefer

## What it looks like

<table>
<tr><td width="50%"><img src="docs/pictures/grid.jpg" alt="Grid"><br>Grid</td><td width="50%"><img src="docs/pictures/list.jpg" alt="List"><br>List</td></tr>
<tr><td width="50%"><img src="docs/pictures/columns.jpg" alt="Columns"><br>Columns</td><td width="50%"><img src="docs/pictures/split.jpg" alt="Two folders side by side"><br>Two folders side by side</td></tr>
<tr><td width="50%"><img src="docs/pictures/find.jpg" alt="Search in names and in contents"><br>Search in names and in contents</td><td width="50%"><img src="docs/pictures/rename.jpg" alt="Rename many files, and see it first"><br>Rename many files, and see it first</td></tr>
<tr><td width="50%"><img src="docs/pictures/commands.jpg" alt="Every command, with its shortcut"><br>Every command, with its shortcut</td><td width="50%"></td></tr>
</table>

## Install

You need a Mac with Apple Silicon and macOS 14 or later.

```sh
brew install --cask kalon-apps/tap/theke
```

Or take the disk image from the [releases](https://github.com/Kalon-apps/Theke/releases) and drag the app into Applications.

macOS stops it the first time, because it is not registered with Apple. Open it once, then go to System Settings, Privacy & Security, and click **Open Anyway**.

Theke only shows files at first. To let it change them, turn on **Allow File Changes** in its settings.

To build it yourself, see the [guide](docs/guide.md).

## Where it comes from

Theke is made after [Luciole](https://github.com/noctalia-dev/luciole), the file manager of Noctalia on Linux, and its color palettes come from [Noctalia](https://github.com/noctalia-dev/noctalia-shell). A few parts come from Thyra, and so from [raymarch](https://github.com/SylvanFranklin/raymarch) by Sylvan Franklin. Thank you all.

## Family

Works alone. Better together.

<table><tr><td align="center"><a href="https://github.com/Kalon-apps/Kalon"><img src="docs/family/kalon.png" width="56" alt=""><br>Kalon</a><br><sub>the bar</sub></td><td align="center"><a href="https://github.com/Kalon-apps/Thyra"><img src="docs/family/thyra.png" width="56" alt=""><br>Thyra</a><br><sub>the launcher</sub></td><td align="center"><a href="https://github.com/Kalon-apps/Theke"><img src="docs/family/theke.png" width="56" alt=""><br>Theke</a><br><sub>the file manager</sub></td><td align="center"><a href="https://github.com/Kalon-apps/Galene"><img src="docs/family/galene.png" width="56" alt=""><br>Galene</a><br><sub>the window manager</sub></td></tr></table>

## Licence

[MIT](LICENSE). What was taken from others is in [NOTICE](NOTICE).
