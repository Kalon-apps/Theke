import Foundation

/// The colours of Kalon, the bar, read from its own files. Nothing is written there, and nothing has to be set up.
public struct Kalon: Equatable, Sendable {
    public let palette: PalettePair
    /// nil if it goes with macOS.
    public let isDark: Bool?
    /// Where the colours stand.
    let file: String

    /// Its settings have a mistake, or are being written; what was read before still counts.
    public struct Unclear: Error {}

    private static func folder(_ home: String) -> String { home + "/.config/kalon" }
    private static func cache(_ home: String) -> String { home + "/Library/Caches/Kalon" }
    /// Files in these places change when the colours do.
    public static func files(home: String, _ now: Kalon?) -> [String] {
        [folder(home) + "/kalon.toml", folder(home) + "/palettes/x.json", cache(home) + "/wallpaper-colors.json"] + (now.map { [$0.file] } ?? [])
    }

    /// nil if it isn't there.
    public static func read(home: String) throws(Unclear) -> Kalon? {
        let folder = folder(home), cache = cache(home)
        guard let text = contents(folder + "/kalon.toml").map({ String(decoding: $0, as: UTF8.self) }) else { return nil }
        let theme = try theme(text), source = theme["source"]?.string ?? "", own = theme["colors"]?.string ?? ""
        let isWallpaper = source.isEmpty || source == "wallpaper"
        let file = !isWallpaper ? folder + "/palettes/" + Paths.name("/" + source) + ".json" : own.isEmpty ? cache + "/wallpaper-colors.json" : Paths.expand(own, from: home, home: home)
        guard let data = contents(file), let palette = PalettePair.read(data, isInk: theme["eink"]?.bool ?? false) else { return nil }
        let mode = theme["mode"]?.string
        return Kalon(palette: palette, isDark: mode == "dark" ? true : mode == "light" ? false : nil, file: file)
    }

    private static func contents(_ path: String) -> Data? {
        Fence.check(path)
        return FileManager.default.contents(atPath: path)
    }
    /// Only this section is read, since the whole file is long and the window waits for it.
    private static func theme(_ text: String) throws(Unclear) -> [String: TOMLValue] {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard let start = lines.firstIndex(where: { $0.hasPrefix("[theme]") }) else { return [:] }
        let rest = lines[(start + 1)...], end = rest.firstIndex { $0.hasPrefix("[") } ?? rest.endIndex
        guard let values = try? TOMLParser.parse(rest[..<end].joined(separator: "\n")).values else { throw Unclear() }
        return values
    }
}
