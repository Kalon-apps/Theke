import AppKit
import TestFolders
import Testing
@testable import Browser
@testable import BrowserCore

/// Every setting changed once in the file: is it seen in the window at once, and does everything look as before when it is taken back?
@Suite(.serialized) @MainActor struct EverySettingTests {
    /// Those that can't be seen in a window that stands still, with the tests that show what they do.
    static let felt: Set<String> = [
        "general.start_in", "general.keys", "general.typing", "general.single_click", "general.double_click", "general.return_key", "general.file_changes", "general.ask_before_trash",
        "general.recent_places", "general.new_tab_in_front", "general.terminal", "general.terminal_command", "look.appearance", "look.motion", "sidebar.disks", "sidebar.disk_images", "list.remember_per_folder", "list.hidden_last", "search.limit",
    ]
    /// What must be so for a setting to have something to show.
    static let needs = ["list.reverse": "", "look.mono_font": "", "list.kind_width": "", "grid.size": "[list]\nview = \"grid\"\n", "columns.width": "[list]\nview = \"columns\"\n", "columns.row_height": "[list]\nview = \"columns\"\n",
                        "columns.show_parents": "[list]\nview = \"columns\"\n"]

    @Test func eachIsSeenAtOnceAndTakenBack() async throws {
        let t = TestFolder.ordinary()
        t.folder("Things/Folder with a name"); t.file("Things/Folder with a name/in.txt", "x"); t.file("Things/.hidden", "h"); t.file("Things/zebra.txt", "a text\nto read\n", changed: 1_700_000_000)
        t.file("Things/a very long name that never fits into the column of names, whatever one does with the window or with its size, and it goes on and on and on until its end.txt", String(repeating: "x", count: 5_000_000))
        t.file("Things/apple.md", "# One\n", changed: 1_790_000_000)
        if let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:]) {
            FileManager.default.createFile(atPath: t.path + "/Things/zz.png", contents: picture)
        }
        let columns = "[\"kind\", \"size\", \"changed\", \"created\", \"added\", \"items\", \"tags\", \"permissions\", \"owner\"]"
        var unseen: [String] = []
        for start in ["", "[list]\nview = \"grid\"\n", "[list]\nview = \"columns\"\n"] {
            let usual = "# mine, stays\n" + (start.isEmpty ? "[list]\ncolumns = \(columns)\n" : start)
            let s = await Stage(t, config: usual, at: "Things", vim: false)
            s.window.window.setContentSize(NSSize(width: 1900, height: 800))
            await s.press("end"); #expect(s.cursor == "zz.png")
            func look() async -> Data? {
                await s.settle(); s.draw(); await s.settle()
                return Snapshot.picture(of: s.window.window)?.tiffRepresentation
            }
            _ = await look()
            var before = try #require(await look())
            // It needs another setting to have something to do.
            if start.isEmpty {
                s.home.file(".config/\(Product.command)/config.toml", usual + "show_hidden = true\n"); s.app.filesChanged()
                let one = await look()
                s.home.file(".config/\(Product.command)/config.toml", usual + "show_hidden = true\nhidden_last = true\n"); s.app.filesChanged()
                #expect(await look() != one)
                s.home.file(".config/\(Product.command)/config.toml", usual); s.app.filesChanged()
                #expect(await look() == before)
            }
            for row in SettingRow.all where !Self.felt.contains("\(row.section).\(row.name)") && (Self.needs["\(row.section).\(row.name)"] ?? "") == start {
                let name = "\(row.section).\(row.name)", other = Self.other(row)
                // These two are about texts, and the picture has the cursor.
                let isAboutTexts = ["look.mono_font", "preview.text"].contains(name), item = isAboutTexts ? "zebra.txt" : "zz.png"
                if s.cursor != item { await s.press(isAboutTexts ? "up" : "end"); before = try #require(await look()) }
                // As a person would write it; the section may be there already.
                var text = usual
                if row.section == "list" { text = row.name == "columns" ? usual.replacingOccurrences(of: columns, with: other) : usual + "\(row.name) = \(other)\n" } else { text += "[\(row.section)]\n\(row.name) = \(other)\n" }
                s.home.file(".config/\(Product.command)/config.toml", text)
                s.app.filesChanged()
                #expect(await s.until { row.write(s.app.settings) == other }, "\(name) was not read again")
                if await look() == before { unseen.append(name) }
                s.home.file(".config/\(Product.command)/config.toml", usual)
                s.app.filesChanged()
                #expect(await s.until { row.write(s.app.settings) != other }, "\(name) was not taken back")
                #expect(s.cursor == item, "\(name)")
                var isBack = false
                for _ in 0..<10 where !isBack { isBack = await look() == before }
                #expect(isBack, "\(name): the window does not look as before")
                if !isBack { s.picture("setting-not-back-" + row.name) }
                #expect(s.config == usual, "nothing is written by itself")
            }
        }
        #expect(unseen.isEmpty, "changed, but nothing is seen: \(unseen)")
    }

    static func other(_ row: SettingRow) -> String {
        let usual = row.write(Settings())
        switch row.name {
        case "palette": return "\"nord\""
        case "accent": return "\"#12a456\""
        case "font", "mono_font": return "\"Courier New\""
        case "columns" where row.section == "list": return "[\"size\"]"
        case "width" where row.section == "columns": return "500"
        case "places": return "[\"home\"]"
        case "group": return "\"kind\""
        default: break
        }
        switch row.control {
        case .flag: return usual == "true" ? "false" : "true"
        case .number(let range): return String(Int(min(range.upperBound, Double(usual)! + 12)))
        case .choice(let all): return "\"" + all.last { "\"\($0)\"" != usual }! + "\""
        default: return "\"x\""
        }
    }
}
