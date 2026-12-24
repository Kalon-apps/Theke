import Foundation

/// Colours for light and for dark.
public struct PalettePair: Equatable, Sendable {
    public let light: Palette, dark: Palette
    public static let own = PalettePair(Palette.light, Palette.dark)
    private init(_ light: Palette, _ dark: Palette) { (self.light, self.dark) = (light, dark) }

    /// Made from the names that Kalon, Noctalia and matugen give to colours, for example "on_surface". nil without the three that are needed.
    init?(light: [String: RGBA]?, dark: [String: RGBA]?, isInk: Bool = false) {
        let l = light.flatMap { PalettePair.palette($0, isDark: false, isInk) }, d = dark.flatMap { PalettePair.palette($0, isDark: true, isInk) }
        guard let first = l ?? d, let second = d ?? l else { return nil }
        (self.light, self.dark) = (first, second)
    }

    private static func palette(_ given: [String: RGBA], isDark: Bool, _ isInk: Bool) -> Palette? {
        // On paper the areas are mixed again, or else the bright ones would all be the same cream.
        let given = isInk ? given.filter { !$0.key.hasPrefix("surface_") && $0.key != "outline_variant" }.mapValues(\.ink) : given
        guard let surface = given["surface"], let text = given["on_surface"], let accent = given["primary"] else { return nil }
        let container = given["surface_container"] ?? surface.mixed(with: text, 0.06)
        let field = given["surface_container_high"] ?? container.mixed(with: text, 0.05)
        let line = given["outline_variant"] ?? surface.mixed(with: text, 0.2), muted = given["on_surface_variant"] ?? text.mixed(with: surface, 0.25)
        let onAccent = given["on_primary"] ?? (accent.contrast(with: surface) >= accent.contrast(with: text) ? surface : text)
        let warning = isInk ? RGBA(hex: isDark ? "#e09a8c" : "#8c2f28")! : given["error"] ?? RGBA(hex: isDark ? "#ffb4ab" : "#ba1a1a")!
        var palette = isDark ? Palette.dark : .light
        for (role, color) in [(.window, container), (.panel, surface), (.field, field), (.line, line), (.text, text), (.muted, muted), (.on_accent, onAccent), (.file, muted), (.warning, warning)] as [(Palette.Role, RGBA)] { palette[role] = color }
        palette.wear(accent, onAccent: onAccent)
        return palette
    }

    // MARK: Files

    /// A palette made for Kalon or Noctalia; nil for anything else.
    public static func read(_ data: Data, isInk: Bool = false) -> PalettePair? {
        guard data.count < 1_000_000, let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return PalettePair(light: side(all["light"]), dark: side(all["dark"]), isInk: isInk)
    }
    private static func side(_ value: Any?) -> [String: RGBA]? {
        guard let table = value as? [String: Any] else { return nil }
        var colors: [String: RGBA] = [:]
        for (name, value) in table { if let color = (value as? String).flatMap(color) { colors[role(name)] = color } }
        return colors
    }
    /// "#abc" stands for "#aabbcc". How much shines through is left out.
    private static func color(_ text: String) -> RGBA? {
        let whole = text.count == 4 && text.hasPrefix("#") ? "#" + text.dropFirst().map { "\($0)\($0)" }.joined() : text
        return RGBA(hex: whole.count == 9 ? String(whole.prefix(7)) : whole)
    }
    /// The older files write mOnSurface, and call two of them by other names.
    private static func role(_ name: String) -> String {
        func snake(_ s: some StringProtocol) -> String { s.reduce(into: "") { $0 += $1.isUppercase ? ($0.isEmpty ? "" : "_") + $1.lowercased() : String($1) } }
        guard name.first == "m", name.dropFirst().first?.isUppercase == true else { return snake(name) }
        let old = snake(name.dropFirst())
        return ["surface_variant": "surface_container", "outline": "outline_variant"][old] ?? old
    }

    // MARK: Known ones

    public static let names = known.map(\.name)
    public static func named(_ name: String) -> PalettePair? {
        guard let one = known.first(where: { $0.name == name }) else { return nil }
        func side(_ colors: String) -> [String: RGBA] {
            Dictionary(uniqueKeysWithValues: zip(["surface", "on_surface", "primary", "on_primary", "surface_container", "on_surface_variant", "outline_variant", "error"], colors.split(separator: " ").map { RGBA(hex: String($0))! }))
        }
        return PalettePair(light: side(one.light), dark: side(one.dark))
    }
    /// From Noctalia (MIT, see NOTICE).
    private static let known: [(name: String, light: String, dark: String)] = [
        ("ayu", "#f8f9fa #42474c #ff8f40 #f8f9fa #e4e6e9 #6e757c #8a9199 #e65050",
            "#0b0e14 #d1d1c7 #e6b450 #0b0e14 #1e222a #8e959e #565b66 #d95757"),
        ("catppuccin", "#eff1f5 #4c4f69 #8839ef #eff1f5 #ccd0da #6c6f85 #a5adcb #d20f39",
            "#1e1e2e #cdd6f4 #cba6f7 #11111b #313244 #a3b4eb #4c4f69 #f38ba8"),
        ("dracula", "#f8f8f2 #282a36 #8332f4 #ffffff #e6e6ea #44475a #cacad3 #ff5555",
            "#282a36 #f8f8f2 #bd93f9 #282a36 #44475a #d6d8e0 #5a5e77 #ff5555"),
        ("eldritch", "#f0f3f4 #1e2029 #fb5bb6 #1e2029 #d5d9db #1e2029 #c9cbcd #fb5b66",
            "#212337 #ebfafa #37f499 #171928 #292e42 #abb4da #3b4261 #f16c75"),
        ("gruvbox", "#fbf1c7 #3c3836 #98971a #fbf1c7 #ebdbb2 #7c6f64 #bdae93 #cc241d",
            "#282828 #fbf1c7 #b8bb26 #282828 #3c3836 #ebdbb2 #57514e #fb4934"),
        ("kanagawa", "#f2ecbc #545464 #6f894e #f2ecbc #e5ddb0 #8a8980 #cfc49c #c84053",
            "#1f1f28 #c8c093 #76946a #1f1f28 #2a2a37 #717c7c #363646 #c34043"),
        ("noctalia", "#dcddea #292b45 #5058b1 #f0eff7 #cfd2e4 #414765 #a4aac9 #a53c59",
            "#15162e #ece9f4 #f7e9a8 #302c1e #20213d #a5a7c6 #3e4166 #ed8296"),
        ("nord", "#eceff4 #2e3440 #5e81ac #eceff4 #e5e9f0 #4c566a #c5cedd #bf616a",
            "#2e3440 #eceff4 #8fbcbb #2e3440 #3b4252 #d8dee9 #505a70 #bf616a"),
        ("rose-pine", "#fffaf3 #575279 #d7827e #faf4ed #f2e9e1 #797593 #dfdad9 #b4637a",
            "#191724 #e0def4 #ebbcba #191724 #26233a #908caa #403d52 #eb6f92"),
        ("tokyo-night", "#e1e2e7 #3760bf #2e7de9 #e1e2e7 #d0d5e3 #6172b0 #b4b5b9 #f52a65",
            "#1a1b26 #c0caf5 #7aa2f7 #16161e #24283b #9aa5ce #353d57 #f7768e"),
    ]
}

extension Palette {
    /// Another accent, with everything that goes with it.
    public mutating func wear(_ accent: RGBA, onAccent: RGBA? = nil) {
        let white = RGBA(hex: "#ffffff")!, black = accent.mixed(with: RGBA(hex: "#000000")!, 0.85)
        self[.accent] = accent
        self[.on_accent] = onAccent ?? (accent.contrast(with: white) >= accent.contrast(with: black) ? white : black)
        self[.selection] = self[.panel].mixed(with: accent, 0.22)
        self[.on_selection] = self[.text]
        self[.folder] = accent
    }
}

extension RGBA {
    func mixed(with other: RGBA, _ part: Double) -> RGBA {
        var out = self
        out.red += (other.red - red) * part
        out.green += (other.green - green) * part
        out.blue += (other.blue - blue) * part
        return out
    }

    /// How Kalon shows a colour as a printed page: only its brightness counts, between charcoal and cream.
    var ink: RGBA {
        func smooth(_ from: Double, _ to: Double, _ x: Double) -> Double {
            let t = min(1, max(0, (x - from) / (to - from)))
            return t * t * (3 - 2 * t)
        }
        let curved = smooth(0.08, 0.92, pow(0.299 * red + 0.587 * green + 0.114 * blue, 1.2))
        let lifted = min(1, curved + smooth(0.3, 0.5, curved) * (1 - smooth(0.5, 0.7, curved)) * 0.1)
        return RGBA(hex: "#1a1a1f")!.mixed(with: RGBA(hex: "#f0ebdb")!, lifted)
    }
}
