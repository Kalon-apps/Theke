import AppKit
import BrowserCore
import FileWorker

/// The tags of files: a list in which each one is switched on and off.
extension BrowserController {
    /// `then` is done when the list is closed.
    func editTags(of paths: [String], then: (() -> Void)? = nil) {
        guard mayChange() else { return }
        let acts = acts
        findTags(of: paths) { [weak self] tags in
            // By now something else may have been begun.
            guard let self, acts == self.acts else { return }
            let list = ChoiceView(look, hint: paths.count == 1 ? "Tags of “\(Paths.name(paths[0]))”, or a new one" : "Tags of \(Wording.grouped(paths.count)) items, or a new one", nothing: "Type the name of a new tag", [])
            list.all = tagLines(tags, paths, list)
            list.offers = { [weak self, weak list] text in
                guard let self, let list, !list.all.contains(where: { $0.title.lowercased() == text.lowercased() }) else { return [] }
                return ([.none] + Tag.Color.inOrder).map { color in
                    Choice(id: "new \(color)", title: "New tag “\(text)”" + (color == .none ? "" : " in " + color.name.lowercased()), sign: .dot(color)) { [weak self, weak list] in
                        if let self, let list { app.ownTags = [Tag(text, color)] + app.ownTags; setTag(Tag(text, color), true, paths, list) }
                    }
                }
            }
            list.opener = .edit_tags
            show(list)
            if let then { list.onClose = { [weak self] in self?.closeOverlays(); then() } }
        }
    }
    private func findTags(of paths: [String], _ then: @escaping @MainActor ([(tag: Tag, howMany: FileInfo.HowMany)]) -> Void) {
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            let tags = FileInfo(paths)?.tags ?? []
            DispatchQueue.main.async { Work.end(); then(tags) }
        }
    }
    /// The usual ones, then those of the user by their names. None changes its place when it is switched.
    private func tagLines(_ now: [(tag: Tag, howMany: FileInfo.HowMany)], _ paths: [String], _ list: ChoiceView) -> [Choice] {
        let usual = Set(Tag.usual.map(\.name))
        var own: [String: Tag] = [:]
        for tag in app.ownTags.reversed() + now.map(\.tag) where !usual.contains(tag.name) { own[tag.name] = tag }
        return (Tag.usual + own.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }).map { tag in
            let howMany = now.first { $0.tag.name == tag.name }?.howMany ?? .none
            return Choice(id: tag.name, title: tag.name, detail: howMany == .some ? "on some of them" : "", sign: .dot(tag.color), isOn: howMany == .all) { [weak self, weak list] in
                if let list { self?.setTag(tag, howMany != .all, paths, list) }
            }
        }
    }
    /// The list stays open for the next one.
    private func setTag(_ tag: Tag, _ on: Bool, _ paths: [String], _ list: ChoiceView) {
        list.clear()
        start(.attributes(paths, on ? .tags(add: [tag.written]) : .tags(remove: [tag.name]))) { [weak self, weak list] _ in
            self?.findTags(of: paths) { tags in if let self, let list { list.all = self.tagLines(tags, paths, list) } }
        }
    }
}
