<img src="assets/theke-app-icon.svg" width="128" alt="">

# Theke

A quick file manager for the Mac, for the keyboard and for the mouse. *Theke* (θήκη) is Greek for a chest to keep things in.

<table>
<tr><td width="50%"><img src="docs/pictures/grid.jpg" alt="Grid with a preview"><br>Grid with a preview</td><td width="50%"><img src="docs/pictures/split.jpg" alt="Two folders side by side"><br>Two folders side by side</td></tr>
<tr><td width="50%"><img src="docs/pictures/find.jpg" alt="Search in names and contents"><br>Search in names and contents</td><td width="50%"><img src="docs/pictures/rename.jpg" alt="See every new name first"><br>See every new name first</td></tr>
</table>

## Features

- Shows a folder with 100,000 files in under a third of a second
- List, columns and grid, with a preview beside the files
- Two folders side by side with `F3`
- Searches names and contents, by kind, date, size and tag
- Renames many files at once and shows every new name first
- Undo and redo for files, even after a restart
- Never writes over a file without asking
- Opens and makes zip and tar archives, and extracts 7z and rar
- The Mac shortcuts you know, Vim if you prefer, and one palette with every command
- Your own commands, and colors from a palette or from your wallpaper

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
