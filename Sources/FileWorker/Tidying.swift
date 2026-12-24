import Foundation

/// Many names at once, folders made around files, aliases and links, and what is in the Trash.
extension Worker {
    func renameMany(_ all: [Renaming], _ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }
    func gather(_ paths: [String], _ folder: String, _ name: String, _ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }
    func link(_ paths: [String], _ folder: String, isAlias: Bool, _ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }
    func putBack(_ paths: [String], _ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }
    func emptyTrash(_ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }
}
