import Darwin
import Foundation

/// New files with something in them: what was on the clipboard, or a copy of a template.
extension Worker {
    /// A taken name gets a number.
    func write(_ data: Data, _ folder: String, _ name: String, _ outcome: inout Outcome) throws {
        try makeFile(name, in: folder, &outcome) { work, new in try hand.makeFile(new, in: work, holding: data, course) }
    }

    /// The new file is the template's, but of now.
    func copyTemplate(_ template: String, _ folder: String, _ name: String, _ outcome: inout Outcome) throws {
        try makeFile(name, in: folder, &outcome) { work, new in
            let (parent, given) = Worker.split(template)
            let source = try Folder(parent)
            guard let facts = try source.facts(given), facts.kind == .file else { throw Trouble.notThere }
            try hand.copy(source, given, to: work, new, course)
            // A template that is locked against changes must not make a file that is.
            if let copy = try work.facts(new), copy.isLocked { try hand.setFlags(new, in: work, copy.flags & ~Facts.locks) }
            try hand.stamp(new, in: work)
        }
    }

    private func makeFile(_ name: String, in folder: String, _ outcome: inout Outcome, _ build: (Folder, String) throws -> Void) throws {
        let target = try Folder(folder)
        outcome.places[target.path] = folder
        try each([target.path(name)], &outcome) { _ in
            if let trouble = Names.check(name) { throw trouble }
            let new = target.path(try Names.spare(name, in: target))
            try makeNew(new, build)
            return new
        }
    }
}
