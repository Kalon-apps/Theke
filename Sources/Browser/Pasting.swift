import AppKit
import BrowserCore
import FileWorker

/// A picture or a text that was copied, to become a file.
enum Clip: Equatable, Sendable {
    case png(Data), tiff(Data), text(String)

    /// Programs often put several kinds there at once: a sheet puts a picture of its cells beside their text,
    /// and a browser the address of a picture beside the picture. The text wins unless it is only an address.
    init?(_ board: NSPasteboard) {
        let text = board.string(forType: .string).flatMap { $0.isEmpty ? nil : $0 }
        let isAddress = text.map { !$0.contains(where: \.isWhitespace) && URL(string: $0)?.scheme?.hasPrefix("http") == true } ?? true
        if isAddress, let png = board.data(forType: .png) { self = .png(png) }
        else if isAddress, let tiff = board.data(forType: .tiff) { self = .tiff(tiff) }
        else if let text { self = .text(text) }
        else { return nil }
    }

    /// The name of the file and what goes into it; nil if the picture can't be read. Turning a large one into
    /// PNG takes a moment, so not on the main thread.
    func file(at date: Date) -> (name: String, data: Data)? {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd 'at' HH.mm"
        let when = format.string(from: date)
        switch self {
        case .png(let data): return ("Picture \(when).png", data)
        case .tiff(let data): return NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]).map { ("Picture \(when).png", $0) }
        case .text(let text): return ("Text \(when).txt", Data(text.utf8))
        }
    }
}

extension BrowserController {
    /// Paste without files on the clipboard.
    func pasteContent() {
        guard let content = app.outside.pastedContent() else { return say("There is nothing to paste") }
        write(content, in: pane.folder)
    }
    func write(_ content: Clip, in folder: String) {
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            let file = content.file(at: Date())
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    Work.end()
                    guard let file else { self?.say("The picture can't be read"); return }
                    self?.start(.write(file.data, in: folder, name: file.name))
                }
            }
        }
    }

    /// The name of a new file, and what it begins with: nothing, or one of the files in the folder "templates" beside the settings.
    func askNewFile() {
        weak var asked: QuestionView?
        askName("New file in “\(pane.title)”") { folder, name in
            asked?.chosen?.value.map { .fromTemplate($0, in: folder, name: name) } ?? .newFile(in: folder, name: name)
        }
        asked = question
        let templates = app.surroundings.settingsFolder + "/templates"
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            let all = BrowserController.templates(in: templates)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    Work.end()
                    if !all.isEmpty { asked?.ways = [.init(title: "Empty file", name: "")] + all.map { .init(title: $0.name, name: $0.name, value: $0.path) } }
                }
            }
        }
    }

    /// The files in a folder by name, each where it really is, so that a link stands for what it leads to.
    nonisolated static func templates(in folder: String) -> [(name: String, path: String)] {
        guard AskDisk.what(folder) == .folder, let names = try? FolderReader.read(folder) else { return [] }
        return (0..<names.count).map(names.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending }.prefix(200).compactMap { name -> (String, String)? in
            guard !name.hasPrefix("."), let real = AskDisk.realPath(folder + "/" + name), AskDisk.what(real) == .file else { return nil }
            return (name, real)
        }.prefix(12).map { $0 }
    }
}
