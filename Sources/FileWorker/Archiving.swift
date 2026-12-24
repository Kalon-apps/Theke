import Foundation

/// Archives: made from files, and files taken out of them.
extension Worker {
    func compress(_ paths: [String], _ goal: String, _ kind: ArchiveKind, _ answers: inout Answers, _ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }
    func extract(_ archive: String, _ folder: String, _ only: [String]?, _ answers: inout Answers, _ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }
}
