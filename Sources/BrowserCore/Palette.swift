import Foundation

public struct RGBA: Equatable, Sendable {
    public var red, green, blue, alpha: Double

    /// "#RRGGBB" or "#RRGGBBAA"; nil for anything else.
    public init?(hex: String) {
        guard hex.hasPrefix("#"), hex.count == 7 || hex.count == 9, hex.dropFirst().allSatisfy(\.isHexDigit), let v = UInt32(hex.dropFirst(), radix: 16)
        else { return nil }
        let all = hex.count == 7 ? v << 8 | 0xFF : v
        func part(_ shift: UInt32) -> Double { Double(all >> shift & 0xFF) / 255 }
        (red, green, blue, alpha) = (part(24), part(16), part(8), part(0))
    }

    public var hex: String {
        func two(_ v: Double) -> String { let n = Int((v * 255).rounded()); return (n < 16 ? "0" : "") + String(n, radix: 16) }
        return "#" + two(red) + two(green) + two(blue) + (alpha < 1 ? two(alpha) : "")
    }

    /// Brightness as the eye sees it, from 0 to 1 (WCAG).
    public var luminance: Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    public func contrast(with other: RGBA) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// All colours of the program. Each has one job.
public struct Palette: Equatable, Sendable {
    public enum Role: String, CaseIterable, Sendable {
        case window, panel, field, line, text, muted, accent, on_accent, selection, on_selection, folder, file, warning

        public var help: String {
            switch self {
            case .window: return "background of the sidebar and the toolbar"
            case .panel: return "background of the files"
            case .field: return "background of the path, the search field, the current tab and text previews"
            case .line: return "separators, and the free part of a disk's bar"
            case .text: return "file names and other text"
            case .muted: return "secondary text"
            case .accent: return "accent color: the current location and view, and the frame around the marked item"
            case .on_accent: return "text and icons on the accent color"
            case .selection: return "background of selected files"
            case .on_selection: return "text on selected files"
            case .folder: return "folder icons"
            case .file: return "file icons"
            case .warning: return "errors, and disks that are nearly full"
            }
        }
    }

    private var colors: [RGBA]
    public init(_ values: [Role: String]) { colors = Role.allCases.map { RGBA(hex: values[$0]!)! } }

    public subscript(role: Role) -> RGBA {
        get { colors[Role.allCases.firstIndex(of: role)!] }
        set { colors[Role.allCases.firstIndex(of: role)!] = newValue }
    }

    public var isDark: Bool { self[.panel].luminance < 0.2 }

    public static let dark = Palette([
        .window: "#1f1d24", .panel: "#17151b", .field: "#2b2831", .line: "#37333e", .text: "#e8e3ea", .muted: "#9a93a1",
        .accent: "#d8b4a0", .on_accent: "#2f1c12", .selection: "#4a3a35", .on_selection: "#f6ece7", .folder: "#d8b4a0", .file: "#b9b1c0",
        .warning: "#f0968a",
    ])
    public static let light = Palette([
        .window: "#ece6e2", .panel: "#fbf9f7", .field: "#e3dbd5", .line: "#d9d0c9", .text: "#26201d", .muted: "#6b5f56",
        .accent: "#8f5138", .on_accent: "#fff8f4", .selection: "#eed9cd", .on_selection: "#2c1a11", .folder: "#a9634a", .file: "#a99c92",
        .warning: "#a8321f",
    ])
}

/// Colours written in a file: some for always, some only for light or dark.
public struct ColorChoice: Equatable, Sendable {
    var always: [Palette.Role: RGBA] = [:]
    var light: [Palette.Role: RGBA] = [:]
    var dark: [Palette.Role: RGBA] = [:]
    public init() {}
    public var isEmpty: Bool { always.isEmpty && light.isEmpty && dark.isEmpty }
    /// The one that is meant for light and dark.
    public func always(_ role: Palette.Role) -> RGBA? { always[role] }

    /// Reads `accent = "#d8b4a0"` lines and the tables `light` and `dark`. Mistakes are added with the name of the key.
    init(_ table: [String: TOMLValue], under parent: String, mistakes: inout [(key: String, message: String)]) {
        func read(_ table: [String: TOMLValue], _ parent: String, _ into: WritableKeyPath<ColorChoice, [Palette.Role: RGBA]>) {
            for (name, value) in table {
                let key = parent.isEmpty ? name : parent + "." + name
                if into == \.always, name == "light" || name == "dark" {
                    guard let sub = value.table else { mistakes.append((key, "\"\(name)\" must be a table of colors")); continue }
                    read(sub, key, name == "light" ? \.light : \.dark)
                } else if let role = Palette.Role(rawValue: name) {
                    guard let color = value.string.flatMap(RGBA.init(hex:)) else {
                        mistakes.append((key, "\"\(name)\" must be a color such as \"#d8b4a0\""))
                        continue
                    }
                    self[keyPath: into][role] = color
                } else {
                    mistakes.append((key, "\"\(name)\" is not a color" + Nearest.hint(name, Palette.Role.allCases.map(\.rawValue))))
                }
            }
        }
        read(table, parent, \.always)
    }

    public func apply(to palette: Palette, dark isDark: Bool) -> Palette {
        var out = palette
        for (role, color) in always { out[role] = color }
        for (role, color) in isDark ? dark : light { out[role] = color }
        return out
    }

    /// Colours made for one wallpaper say themselves whether they are dark.
    public var isDark: Bool? { (always[.panel] ?? always[.window]).map { $0.luminance < 0.2 } }

    /// Reads colors.toml.
    public static func parse(_ text: String) throws -> ColorChoice {
        let document: (values: [String: TOMLValue], lines: [String: Int])
        do { document = try TOMLParser.parse(text) } catch let error as TOMLError { throw Mistakes(error) }
        var mistakes: [(key: String, message: String)] = []
        let choice = ColorChoice(document.values, under: "", mistakes: &mistakes)
        if let first = Mistakes(mistakes, lines: document.lines) { throw first }
        return choice
    }
}
