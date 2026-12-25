import AppKit
import BrowserCore
import ImageIO
import QuickLookThumbnailing

/// Finds out what the preview shows, away from the main thread. What is no longer wanted is dropped.
@MainActor final class PreviewLoader {
    struct Item {
        let path: String
        let name: String
        let entry: Entry
        let kind: Kind
        let ending: String
        /// false for a folder about which macOS would ask the user.
        let mayLook: Bool
        /// The archive it is in.
        var archive: String?
    }
    private var stop: StopSign?
    private var request: QLThumbnailGenerator.Request?
    private var shown: (path: String, entry: Entry, side: CGFloat, mayLook: Bool)?

    func cancel() {
        stop?.raise()
        request.map(QLThumbnailGenerator.shared.cancel)
        (stop, request, shown) = (nil, nil, nil)
    }

    /// `show` is called with everything that is known, and again when a picture has come.
    func load(_ item: Item, side: CGFloat, _ look: Look, show: @escaping (Preview) -> Void) {
        if let shown, shown.path == item.path, shown.entry == item.entry, shown.side == side, shown.mayLook == item.mayLook { return }
        cancel()
        shown = (item.path, item.entry, side, item.mayLook)
        let stop = StopSign(), settings = look.settings
        self.stop = stop
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            // Someone who runs down a list wants the names, not every preview on the way.
            usleep(30_000)
            guard !stop.isUp else { return Work.endLater() }
            let preview = item.archive.map { Inside.preview(item, in: $0, settings, side: side) { !stop.isUp } } ?? PreviewLoader.read(item, settings)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    Work.end()
                    guard !stop.isUp else { return }
                    let wantsPicture = settings.previewPictures && preview.text == nil && item.entry.isReadableFile || item.entry.flags.contains(.package)
                    guard wantsPicture, settings.previewPictures, item.archive == nil else { return show(preview) }
                    self.picture(item, side: side, stop, preview, show)
                }
            }
        }
    }

    private func picture(_ item: Item, side: CGFloat, _ stop: StopSign, _ preview: Preview, _ show: @escaping (Preview) -> Void) {
        let request = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: item.path, isDirectory: false), size: CGSize(width: side, height: side * 1.35), scale: 2, representationTypes: .thumbnail)
        self.request = request
        // The words come first only if the picture takes its time; both at once is calmer.
        var isShown = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { if !isShown, !stop.isUp { isShown = true; show(preview) } }
        Work.begin()
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { picture, _ in
            let image = picture?.cgImage
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    Work.end()
                    guard !stop.isUp else { return }
                    var preview = preview
                    preview.picture = image
                    if image != nil || !isShown { isShown = true; show(preview) }
                }
            }
        }
    }

    // MARK: Reading, never on the main thread

    private nonisolated static func read(_ item: Item, _ settings: Settings) -> Preview {
        Fence.check(item.path)
        let e = item.entry, wording = settings.wording
        var p = Preview(name: item.name, symbol: item.kind.symbol, symbolRole: item.kind.family == .folder ? .folder : .file)
        if e.flags.contains(.link) {
            let target = (try? FileManager.default.destinationOfSymbolicLink(atPath: item.path)) ?? "?"
            p.facts.append(("Original", target))
            if e.flags.contains(.brokenLink) { p.note = "The original can't be found."; return p }
        }
        if e.opensAsFolder {
            p.facts.insert(("Kind", item.kind.name), at: 0)
            if e.flags.contains(.onlyInCloud) { p.note = "Stored in iCloud"; p.facts += dates(e, wording); return p }
            if !item.mayLook { p.facts += dates(e, wording); return p }
            switch Result(catching: { try FolderReader.read(item.path) }) {
            case .success(let listing):
                let hidden = listing.entries.filter { $0.flags.contains(.hidden) }.count
                p.facts.append(("Contains", Wording.count(listing.count - hidden, "item") + (hidden > 0 ? ", \(Wording.grouped(hidden)) hidden" : "")))
            case .failure(let error): p.note = error as? ReadError == .noPermission ? "You don't have permission to view its contents." : "It can't be opened."
            }
            p.facts += dates(e, wording)
            return p
        }
        let type = UTType(filenameExtension: item.ending)
        p.facts.insert(("Kind", type.flatMap(\.localizedDescription).map(capitalized) ?? item.kind.name), at: 0)
        if !e.flags.contains(.package) { p.facts.append(("Size", wording.size(e.size))) }
        if e.flags.contains(.onlyInCloud) { p.note = "Stored in iCloud. No preview available."; p.facts += dates(e, wording); return p }
        if e.isReadableFile {
            if item.kind.family == .picture, let pixels = pixels(item.path) { p.facts.append(("Dimensions", pixels)) }
            if item.kind.family == .pdf, let pages = CGPDFDocument(URL(fileURLWithPath: item.path, isDirectory: false) as CFURL)?.numberOfPages { p.facts.append(("Pages", Wording.grouped(pages))) }
            if settings.previewText, mayBeText(item), let text = TextReader.lines(item.path) {
                p.text = text
                p.isMarkdown = ["md", "markdown"].contains(item.ending)
            }
        }
        p.facts += dates(e, wording)
        return p
    }

    /// Documents of office programs are not texts, even if one happens to look like it.
    nonisolated static func mayBeText(_ item: Item) -> Bool {
        switch item.kind.family {
        case .text: return !["doc", "docx", "odt", "pages", "rtfd", "epub", "mobi"].contains(item.ending)
        case .table: return ["csv", "tsv"].contains(item.ending)
        case .code, .other, .program: return true
        default: return false
        }
    }

    private nonisolated static func capitalized(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    private nonisolated static func dates(_ e: Entry, _ wording: Wording) -> [(String, String)] {
        [("Modified", wording.exactDate(e.modified)), ("Created", wording.exactDate(e.created))]
    }

    /// Width and height. Reads only the head of the file, not the picture.
    nonisolated static func pixels(_ path: String) -> String? {
        Fence.check(path)
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let wide = all[kCGImagePropertyPixelWidth] as? Int, let high = all[kCGImagePropertyPixelHeight] as? Int else { return nil }
        // Cameras turn the picture with a mark instead of its pixels; 5 to 8 lie on their side.
        let lies = (all[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return lies ? "\(high) × \(wide)" : "\(wide) × \(high)"
    }
}

extension Work {
    nonisolated static func endLater() { DispatchQueue.main.async { end() } }
}

/// The beginning of a file, if it is a text.
enum TextReader {
    static let limit = 64 * 1024

    static func lines(_ path: String) -> [String]? {
        // The check of the kind came earlier; a pipe that took the place of the file since must not hold us up.
        let file = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var s = stat()
        guard fstat(file, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: limit)
        let count = Darwin.read(file, &bytes, limit)
        guard count > 0 else { return nil }
        return lines(Array(bytes[..<count]), isWhole: count < limit)
    }

    static func lines(_ bytes: [UInt8], isWhole: Bool) -> [String]? {
        guard let text = text(bytes, isWhole: isWhole) else { return nil }
        var lines = text.split(maxSplits: 200, omittingEmptySubsequences: false, whereSeparator: \.isNewline).prefix(200)
            .map { String($0.prefix(400)).replacingOccurrences(of: "\t", with: "    ") }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.isEmpty ? nil : lines
    }

    private static func text(_ bytes: [UInt8], isWhole: Bool) -> String? {
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]) { return String(bytes: bytes, encoding: .utf16) }
        guard !bytes.contains(0) else { return nil }
        // The end of the piece can cut a character in two.
        for cut in 0...(isWhole ? 0 : 3) { if let text = String(bytes: bytes.dropLast(cut), encoding: .utf8) { return text } }
        // Older texts use one byte for a letter. Many control characters mean it isn't a text at all.
        let odd = bytes.reduce(0) { $0 + ($1 < 32 && ![9, 10, 12, 13, 27].contains($1) ? 1 : 0) }
        return odd == 0 ? String(bytes: bytes, encoding: .windowsCP1252) : nil
    }
}
