/// What an item is, in one word for the list. The preview shows macOS's longer description.
public struct Kind: Equatable, Sendable {
    /// Decides the icon.
    public enum Family: String, CaseIterable, Sendable {
        case folder, program, picture, film, sound, pdf, text, code, table, slides, archive, disk, font, link, other
    }
    public let family: Family
    public let name: String

    public static func of(_ listing: Listing, _ i: Int) -> Kind {
        let e = listing.entries[i]
        if e.flags.contains(.brokenLink) { return Kind(family: .link, name: "Broken Link") }
        if e.flags.contains(.special) { return Kind(family: .other, name: "Special") }
        if e.opensAsFolder { return Kind(family: .folder, name: e.flags.contains(.link) ? "Link to Folder" : "Folder") }
        let ending = listing.fileExtension(i)
        if let family = families[ending] { return Kind(family: family, name: word(family)) }
        if e.flags.contains(.package) { return Kind(family: .other, name: "Package") }
        if ending.isEmpty {
            if e.flags.contains(.executable) { return Kind(family: .program, name: "Executable") }
            return Kind(family: .other, name: "File")
        }
        // "Invoice no. 12 of 2026" has no ending in any useful sense.
        guard ending.count <= 8, !ending.contains(" ") else { return Kind(family: .other, name: "File") }
        return Kind(family: .other, name: ending.uppercased() + " file")
    }

    static func word(_ family: Family) -> String {
        switch family {
        case .folder: return "Folder"
        case .program: return "Application"
        case .picture: return "Image"
        case .film: return "Movie"
        case .sound: return "Audio"
        case .pdf: return "PDF"
        case .text: return "Text"
        case .code: return "Code"
        case .table: return "Spreadsheet"
        case .slides: return "Presentation"
        case .archive: return "Archive"
        case .disk: return "Disk Image"
        case .font: return "Font"
        case .link: return "Link"
        case .other: return "File"
        }
    }

    private static let families: [String: Family] = {
        let groups: [(Family, String)] = [
            (.program, "app exe command msi"),
            (.picture, "jpg jpeg png gif heic heif webp avif tif tiff bmp svg ico icns raw dng cr2 cr3 nef arw orf rw2 raf psd ai eps xcf jxl jp2 tga"),
            (.film, "mp4 m4v mov mkv webm avi wmv flv mpg mpeg mts m2ts 3gp ogv"),
            (.sound, "mp3 m4a aac flac wav aif aiff ogg oga opus wma mid midi caf alac m4b"),
            (.pdf, "pdf"),
            (.text, "txt md markdown rst rtf rtfd doc docx odt pages tex log org adoc epub mobi srt vtt"),
            (.code, """
                swift c h cc cpp cxx hpp m mm rs go zig java kt kts scala rb py pyi pl php lua js mjs cjs ts tsx jsx vue svelte css scss sass \
                less html htm xml json json5 jsonc yaml yml toml ini cfg conf plist sh bash zsh fish ps1 bat sql r jl hs elm ex exs erl clj \
                lisp el vim nix cmake gradle dart cs fs vb asm s typ diff patch lock graphql proto ipynb
                """),
            (.table, "csv tsv xls xlsx ods numbers"),
            (.slides, "ppt pptx odp key"),
            (.archive, "zip tar gz tgz bz2 tbz xz txz zst 7z rar lz lz4 jar war cpio deb rpm pkg mpkg xip cab"),
            (.disk, "dmg iso img sparsebundle sparseimage vmdk qcow2 vdi"),
            (.font, "ttf otf ttc woff woff2 dfont"),
        ]
        var all: [String: Family] = [:]
        for (family, endings) in groups { for ending in endings.split(separator: " ") { all[String(ending)] = family } }
        return all
    }()
}
