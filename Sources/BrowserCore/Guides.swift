/// The starting settings file and the pages in docs, made from the same lists that the program uses.
public enum Guides {
    /// Every setting with its usual value, switched off by a "#", so that later versions can still improve what you left alone.
    public static func startingFile() -> String {
        let usual = Settings()
        var out = """
            # Settings of \(Product.name). Take away the "#" in front of a line and change it; it counts as soon as you save.
            # A mistake changes nothing: \(Product.name) says at the bottom of its window which line it is in.

            """
        for section in SettingRow.sections {
            out += "\n# \(SettingRow.sectionHelp[section]!)\n[\(section)]\n"
            for row in SettingRow.all where row.section == section { out += "# \(row.name) = \(row.write(usual))  # \(row.help)\n" }
        }
        out += "\n# Your own keys, for example: down = [\"down\", \"ctrl+n\"]. An empty list takes all keys away from a command.\n[keys]\n"
        for command in Command.all {
            out += "# \(command.rawValue) = \(SettingRow.write(command.info.keys))  # \(command.title)\n"
        }
        out += "\n# Single colours. For light or dark only, write them under [colors.light] or [colors.dark].\n[colors]\n"
        for role in Palette.Role.allCases { out += "# \(role.rawValue) = \"\(Palette.dark[role].hex)\"  # \(role.help)\n" }
        return out
    }

    public static func keysPage() -> String {
        var out = """
            # Keys

            Usually letters type a name: the folder shows only what fits, and `return` opens what is marked. With `keys = "vim"` under `[general]` in \
            `~/.config/\(Product.command)/config.toml` letters are keys as well; everything in the first column works in both.

            Every key can be changed under `[keys]` in the same file. Write the name of the command and its keys, for example \
            `down = ["down", "ctrl+n"]`. Two keys with a space between them are pressed one after the other. `cmd+shift+p` in the program finds every command, \
            and `cmd+/` shows this list with your own keys.

            This page is made by `scripts/make-docs.sh` from the list in `Command.swift`.

            """
        for group in Command.Group.allCases {
            out += "\n## \(group.rawValue)\n\n| | Keys | More with `keys = \"vim\"` | Name in the settings |\n| --- | --- | --- | --- |\n"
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

            `Cmd+,` opens a window for them. It writes into `~/.config/\(Product.command)/config.toml` and leaves everything else in the file \
            as it is, also your comments. The file is not needed, and it only has to name what you want different. \
            It is read again as soon as you save it. If there is a mistake in it, nothing changes, and the line at the bottom of the window says where it is. \
            `\(Product.command) --check` checks the file without opening a window. `Cmd+Alt+,` opens it, and makes one with every setting in it if there is none.

            This page is made by `scripts/make-docs.sh` from the table in `SettingsTable.swift`.

            """
        for section in SettingRow.sections {
            out += "\n## [\(section)]\n\n\(SettingRow.sectionHelp[section]!).\n\n| Name | Usual value | It can be | What it does |\n| --- | --- | --- | --- |\n"
            for row in SettingRow.all where row.section == section {
                out += "| `\(row.name)` | `\(row.write(usual))` | \(row.accepts) | \(row.help) |\n"
            }
        }
        out += """

            ## [keys]

            See [keys.md](keys.md).

            ## [colors]

            Colours are written as `"#d8b4a0"`. Those under `[colors]` count always, those under `[colors.light]` and `[colors.dark]` only then. \
            `~/.config/\(Product.command)/colors.toml` has the same names without the word `[colors]`; it is meant for programs such as Kalon that \
            write colours from the wallpaper. What you write in `config.toml` wins over it.

            | Name | Dark | Light | Where |
            | --- | --- | --- | --- |

            """
        for role in Palette.Role.allCases {
            out += "| `\(role.rawValue)` | `\(Palette.dark[role].hex)` | `\(Palette.light[role].hex)` | \(role.help) |\n"
        }
        return out
    }
}
