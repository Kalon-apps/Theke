import AppKit
import BrowserCore
import UniformTypeIdentifiers

/// Colours, fonts and measures for all windows, made once from the settings. When a setting or a colour
/// changes there is a new one, and with it empty stores of drawn text and icons.
@MainActor final class Look {
    var settings: Settings
    let palette: Palette
    let lines: TextLines
    let symbols: Symbols
    let radius: CGFloat

    init(_ settings: Settings, _ palette: Palette) {
        self.settings = settings
        self.palette = palette
        lines = TextLines(Fonts(settings), palette)
        symbols = Symbols(palette)
        radius = settings.cornerRadius
    }

    func color(_ role: Palette.Role) -> CGColor { palette[role].cgColor }
    var appearance: NSAppearance? { NSAppearance(named: palette.isDark ? .darkAqua : .aqua) }
}

extension RGBA {
    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
}

/// The few kinds of text in the window.
enum TextFont: Int, CaseIterable { case normal, strong, small, title, mono, heading }

struct Fonts {
    let all: [NSFont]
    subscript(kind: TextFont) -> NSFont { all[kind.rawValue] }

    init(_ s: Settings) {
        func font(_ size: Double, _ weight: NSFont.Weight) -> NSFont {
            guard !s.font.isEmpty, let own = NSFont(name: s.font, size: size) ?? Fonts.family(s.font, size, weight) else { return .systemFont(ofSize: size, weight: weight) }
            return weight == .regular ? own : Fonts.family(own.familyName ?? s.font, size, weight) ?? own
        }
        let mono = s.monoFont.isEmpty ? nil : NSFont(name: s.monoFont, size: s.fontSize - 1.5) ?? Fonts.family(s.monoFont, s.fontSize - 1.5, .regular)
        all = [font(s.fontSize, .regular), font(s.fontSize, .medium), font(s.fontSize - 1.5, .medium), font(s.fontSize + 1.5, .semibold),
               mono ?? .monospacedSystemFont(ofSize: s.fontSize - 1.5, weight: .regular), font(s.fontSize + 8, .bold)]
    }

    private static func family(_ name: String, _ size: Double, _ weight: NSFont.Weight) -> NSFont? {
        let steps = weight == .regular ? 5 : weight == .medium ? 6 : 8
        return NSFontManager.shared.font(withFamily: name, traits: [], weight: steps, size: size)
    }
}

/// Lines of text laid out once and kept, so that a name that scrolls back into view is not laid out twice.
/// From Thyra (MIT, see NOTICE), with cutting in the middle.
@MainActor final class TextLines {
    struct Style: Hashable {
        let font: TextFont
        let role: Palette.Role
    }
    struct Line { let line: CTLine, width: CGFloat }
    private struct Key: Hashable { let text: String, style: Style, width: Int, middle: Bool }

    private let fonts: Fonts
    private let palette: Palette
    private var kept: [Key: Line] = [:]
    private var keptWrapped: [Key: [Line]] = [:]
    private var attributes: [Style: CFDictionary] = [:]
    /// About four screens full. More would only cost memory.
    private static let limit = 500

    init(_ fonts: Fonts, _ palette: Palette) { self.fonts = fonts; self.palette = palette }

    func font(_ kind: TextFont) -> NSFont { fonts[kind] }

    /// `width` cuts the text with "…" if it is longer; nil leaves it whole.
    func line(_ text: String, _ style: Style, width: CGFloat? = nil, middle: Bool = false) -> Line {
        let key = Key(text: text, style: style, width: width.map { max(1, Int($0)) } ?? 0, middle: middle)
        if let line = kept[key] { return line }
        var line = CTLineCreateWithAttributedString(string(text, style))
        var length = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        if let width, length > width {
            let dots = CTLineCreateWithAttributedString(string("…", style))
            line = CTLineCreateTruncatedLine(line, Double(max(1, width)), middle ? .middle : .end, dots) ?? dots
            length = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        }
        if kept.count >= TextLines.limit { kept.removeAll(keepingCapacity: true) }
        let made = Line(line: line, width: length)
        kept[key] = made
        return made
    }

    /// At most two lines, broken between words if there is a good place; of the second one the middle or the end is left out if need be.
    func wrapped(_ text: String, _ style: Style, width: CGFloat, cutMiddle: Bool) -> [Line] {
        let key = Key(text: text, style: style, width: max(1, Int(width)), middle: cutMiddle)
        if let lines = keptWrapped[key] { return lines }
        let whole = line(text, style)
        var lines = [whole]
        if whole.width > width {
            let typesetter = CTTypesetterCreateWithAttributedString(string(text, style))
            let count = CTTypesetterSuggestLineBreak(typesetter, 0, Double(max(1, width)))
            let letters = text as NSString
            let first = letters.substring(to: min(count, letters.length)), rest = letters.substring(from: min(count, letters.length))
            lines = [line(first.trimmingCharacters(in: .whitespaces), style, width: width), line(rest, style, width: width, middle: cutMiddle)]
        }
        if keptWrapped.count >= TextLines.limit { keptWrapped.removeAll(keepingCapacity: true) }
        keptWrapped[key] = lines
        return lines
    }

    /// Cut into lines between its words.
    func wrapped(_ text: String, _ style: Style, width: CGFloat) -> [String] {
        var all: [String] = [], here = ""
        for word in text.split(separator: " ", omittingEmptySubsequences: false) {
            let longer = here.isEmpty ? String(word) : here + " " + word
            if !here.isEmpty, line(longer, style).width > width { all.append(here); here = String(word) } else { here = longer }
        }
        return all + [here]
    }

    func string(_ text: String, _ style: Style) -> CFAttributedString {
        // A line break in a name would end the line; it is shown as a sign instead.
        let text = text.contains(where: \.isNewline) ? String(text.map { $0.isNewline ? "␤" : $0 }) : text
        if attributes[style] == nil {
            attributes[style] = [kCTFontAttributeName: fonts[style.font], kCTForegroundColorAttributeName: palette[style.role].cgColor] as CFDictionary
        }
        return CFAttributedStringCreate(nil, text as CFString, attributes[style])
    }
}

/// Apple's symbols in the colours of the palette, and the icons of macOS, each drawn once and kept.
@MainActor final class Symbols {
    private struct Key: Hashable { let name: String, role: Palette.Role, size: Int, bold: Bool }
    private let palette: Palette
    private var kept: [Key: (CGImage, CGSize)] = [:]
    private struct Icon: Hashable { let name: String, size: Int }
    private var icons: [Icon: CGImage] = [:]
    /// Pixels for one point; one picture serves both kinds of screen.
    nonisolated static let scale: CGFloat = 2

    init(_ palette: Palette) { self.palette = palette }

    func symbol(_ name: String, _ role: Palette.Role, _ size: CGFloat, bold: Bool = false) -> (image: CGImage, size: CGSize)? {
        let key = Key(name: name, role: role, size: Int(size * 2), bold: bold)
        if let found = kept[key] { return found }
        let how = NSImage.SymbolConfiguration(pointSize: size, weight: bold ? .semibold : .regular)
            .applying(.init(hierarchicalColor: palette[role].nsColor)).applying(.preferringMonochrome())
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(how) else { return nil }
        guard let drawn = Symbols.draw(image, image.size, tint: palette[role].nsColor) else { return nil }
        kept[key] = (drawn, image.size)
        return (drawn, image.size)
    }

    /// The icon macOS shows for this kind of file; one for each ending, so that files are not asked one by one.
    func icon(ending: String, isFolder: Bool, size: CGFloat) -> CGImage? {
        let key = Icon(name: isFolder ? "/" : ending, size: Int(size))
        if let found = icons[key] { return found }
        let type = isFolder ? UTType.folder : UTType(filenameExtension: ending) ?? .data
        let image = NSWorkspace.shared.icon(for: type)
        icons[key] = Symbols.draw(image, CGSize(width: size, height: size), tint: nil)
        return icons[key]
    }

    /// The icon of one program, which has its own.
    /// It is read in the background; until then there is none, and `ready` tells when to draw again.
    func icon(path: String, size: CGFloat, ready: @escaping @MainActor () -> Void) -> CGImage? {
        let key = Icon(name: path, size: Int(size))
        if let found = icons[key] { return found }
        guard asked.insert(key).inserted else { return nil }
        if icons.count > 300 { icons.removeAll(); asked = [key] }
        Work.begin()
        Symbols.queue.async {
            let image = Symbols.draw(AskDisk.icon(path), CGSize(width: size, height: size), tint: nil)
            DispatchQueue.main.async {
                Work.end()
                MainActor.assumeIsolated { [weak self] in
                    self?.icons[key] = image
                    ready()
                }
            }
        }
        return nil
    }
    private var asked: Set<Icon> = []
    private static let queue = DispatchQueue(label: "icons", qos: .userInitiated)

    /// `tint` gives all of it one color.
    nonisolated static func draw(_ image: NSImage, _ size: CGSize, tint: NSColor?) -> CGImage? {
        let wide = Int((size.width * scale).rounded(.up)), high = Int((size.height * scale).rounded(.up))
        guard wide > 0, high > 0, let c = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let before = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        let all = NSRect(x: 0, y: 0, width: wide, height: high)
        image.draw(in: all)
        if let tint {
            tint.set()
            all.fill(using: .sourceIn)
        }
        NSGraphicsContext.current = before
        return c.makeImage()
    }
}

/// Draws into a view that counts from the top.
@MainActor struct Painter {
    let context: CGContext
    let look: Look

    init?(_ look: Look) {
        guard let context = NSGraphicsContext.current?.cgContext else { return nil }
        self.context = context
        self.look = look
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    }

    /// One line, its small letters centred on `middle`. Returns how wide it is.
    @discardableResult func text(_ text: String, _ font: TextFont, _ role: Palette.Role, x: CGFloat, middle: CGFloat, width: CGFloat? = nil,
                                 cutMiddle: Bool = false, fromRight: Bool = false) -> CGFloat {
        if let width, width < 2 { return 0 }
        let line = look.lines.line(text, .init(font: font, role: role), width: width, middle: cutMiddle)
        let base = ((middle + look.lines.font(font).capHeight / 2) * 2).rounded() / 2
        context.textPosition = CGPoint(x: fromRight ? x - line.width : x, y: base)
        CTLineDraw(line.line, context)
        return line.width
    }

    /// A line that was laid out before.
    func line(_ line: TextLines.Line, _ font: TextFont, x: CGFloat, middle: CGFloat) {
        context.textPosition = CGPoint(x: x, y: ((middle + look.lines.font(font).capHeight / 2) * 2).rounded() / 2)
        CTLineDraw(line.line, context)
    }

    func image(_ image: CGImage, _ rect: CGRect) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    /// A symbol around a point.
    func symbol(_ name: String, _ role: Palette.Role, at center: CGPoint, size: CGFloat, bold: Bool = false) {
        guard let s = look.symbols.symbol(name, role, size, bold: bold) else { return }
        let x = ((center.x - s.size.width / 2) * 2).rounded() / 2, y = ((center.y - s.size.height / 2) * 2).rounded() / 2
        image(s.image, CGRect(origin: CGPoint(x: x, y: y), size: s.size))
    }

    /// The dot of a tag; without a colour only a ring.
    func dot(_ color: Tag.Color, at center: CGPoint, size: CGFloat) {
        let rect = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
        guard let fill = color.shown else { return frame(rect.insetBy(dx: 0.5, dy: 0.5), .muted, radius: size, width: 1.2) }
        context.setFillColor(fill)
        context.fillEllipse(in: rect)
    }

    func fill(_ rect: CGRect, _ role: Palette.Role, radius: CGFloat = 0, opacity: CGFloat = 1) {
        context.setFillColor(look.color(role).copy(alpha: look.palette[role].alpha * opacity)!)
        if radius <= 0 { context.fill(rect); return }
        context.addPath(Painter.rounded(rect, radius))
        context.fillPath()
    }

    func frame(_ rect: CGRect, _ role: Palette.Role, radius: CGFloat, width: CGFloat = 1) {
        context.setStrokeColor(look.color(role))
        context.setLineWidth(width)
        context.addPath(Painter.rounded(rect.insetBy(dx: width / 2, dy: width / 2), radius))
        context.strokePath()
    }

    static func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
        let r = min(radius, rect.width / 2, rect.height / 2)
        return CGPath(roundedRect: rect, cornerWidth: max(0, r), cornerHeight: max(0, r), transform: nil)
    }
}

extension Tag.Color {
    /// The colours everybody knows from the Finder. They mean something, so they are the same in every palette.
    var shown: CGColor? {
        let hex: String
        switch self {
        case .none: return nil
        case .gray: hex = "#98989d"
        case .green: hex = "#4cc35c"
        case .purple: hex = "#b266d9"
        case .blue: hex = "#3d8ef7"
        case .yellow: hex = "#f0bd1c"
        case .red: hex = "#f5524a"
        case .orange: hex = "#f7922d"
        }
        return RGBA(hex: hex)!.cgColor
    }
}

extension Kind {
    /// Apple's symbol for this kind.
    var symbol: String {
        switch family {
        case .folder: return "folder.fill"
        case .program: return "app.fill"
        case .picture: return "photo.fill"
        case .film: return "film.fill"
        case .sound: return "music.note"
        case .pdf: return "doc.richtext.fill"
        case .text: return "doc.text.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .table: return "tablecells.fill"
        case .slides: return "rectangle.on.rectangle.angled.fill"
        case .archive: return "archivebox.fill"
        case .disk: return "opticaldiscdrive.fill"
        case .font: return "textformat"
        case .link: return "link"
        case .other: return "doc.fill"
        }
    }
    var role: Palette.Role { family == .folder ? .folder : family == .link ? .warning : .file }
}

extension AskDisk {
    /// The icon macOS shows for one item.
    static func icon(_ path: String) -> NSImage {
        _ = what(path)
        return NSWorkspace.shared.icon(forFile: path)
    }
}
