/// The starting settings file and the pages in docs, made from the same lists that the program uses.
public enum Guides {
    /// Every setting with its usual value, switched off by a "#", so that later versions can still improve what you left alone.
    public static func startingFile() -> String {
        let usual = Settings()
        var out = """
            # Settings of \(Product.name). Remove the "#" at the start of a line and change the value. It applies as soon as you save.
            # If there is a mistake, nothing changes and the status bar shows the line.

            """
        for section in SettingRow.sections {
            out += "\n# \(SettingRow.sectionHelp[section]!)\n[\(section)]\n"
            for row in SettingRow.all where row.section == section { out += "# \(row.name) = \(row.write(usual))  # \(row.help)\n" }
        }
        out += "\n# Keyboard shortcuts, for example: down = [\"down\", \"ctrl+n\"]. An empty list removes all shortcuts of a command.\n[keys]\n"
        for command in Command.all {
            out += "# \(command.rawValue) = \(SettingRow.write(command.info.keys))  # \(command.title)\n"
        }
        out += "\n# Individual colors. For light or dark only, put them under [colors.light] or [colors.dark].\n[colors]\n"
        for role in Palette.Role.allCases { out += "# \(role.rawValue) = \"\(Palette.dark[role].hex)\"  # \(role.help)\n" }
        return out
    }

    public static func keysPage() -> String {
        var out = """
            # Keyboard Shortcuts

            By default, typing letters filters the folder, and `return` opens the marked item. With `keys = "vim"` under `[general]` in \
            `~/.config/\(Product.command)/config.toml` letters are commands as well; the shortcuts in the first column work in both.

            Every shortcut can be changed in Settings under Keyboard Shortcuts, or under `[keys]` in the same file. Write the name of the command and its shortcuts, for example \
            `down = ["down", "ctrl+n"]`. Two keys with a space between them are pressed one after the other. `cmd+shift+p` opens the Command Palette with every command, \
            and `cmd+/` shows this list with your own shortcuts.

            This page is made by `scripts/make-docs.sh` from the list in `Command.swift`.

            """
        for group in Command.Group.allCases {
            out += "\n## \(group.rawValue)\n\n| Command | Shortcuts | Also with `keys = \"vim\"` | Name in config.toml |\n| --- | --- | --- | --- |\n"
            for command in Command.all where command.info.group == group {
                func written(_ keys: [String]) -> String { keys.map { "`\($0)`" }.joined(separator: " ") }
                out += "| \(command.title) | \(written(command.info.keys)) | \(written(command.info.vim)) | `\(command.rawValue)` |\n"
            }
        }
        return out
    }

    public static func settingsPage() -> String {
        let usual = Settings()
        var out = """
            # Settings

            `Cmd+,` opens Settings. The window writes to `~/.config/\(Product.command)/config.toml` and leaves everything else in the file \
            unchanged, including your comments. The file is optional and only needs what you want to change. \
            It is read again as soon as you save it. If there is a mistake in it, nothing changes, and the status bar shows the line. \
            `\(Product.command) --check` checks the file without opening a window. `Cmd+Alt+,` opens the file, and creates one with every setting if there is none.

            This page is made by `scripts/make-docs.sh` from the table in `SettingsTable.swift`.

            """
        for section in SettingRow.sections {
            out += "\n## [\(section)]\n\n\(SettingRow.sectionHelp[section]!).\n\n| Name | Default | Accepts | What it does |\n| --- | --- | --- | --- |\n"
            for row in SettingRow.all where row.section == section {
                out += "| `\(row.name)` | `\(row.write(usual))` | \(row.accepts) | \(row.help) |\n"
            }
        }
        out += """

            ## [keys]

            See [keys.md](keys.md).

            ## [colors]

            Colors are written as `"#d8b4a0"`. Those under `[colors]` always apply, those under `[colors.light]` and `[colors.dark]` only then. \
            `~/.config/\(Product.command)/colors.toml` has the same names without the word `[colors]`; it is meant for apps such as Kalon that \
            create colors from the wallpaper. `config.toml` takes precedence.

            | Name | Dark | Light | Used for |
            | --- | --- | --- | --- |

            """
        for role in Palette.Role.allCases {
            out += "| `\(role.rawValue)` | `\(Palette.dark[role].hex)` | `\(Palette.light[role].hex)` | \(role.help) |\n"
        }
        return out
    }
}
