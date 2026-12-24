import Darwin
import Foundation
import TestFolders
import Testing
@testable import FileWorker

/// New files with something in them.
@Suite struct MakingTests {
    let b = Bench()
    init() { b.folder.folder("out"); b.folder.file("templates/Letter.txt", "Dear ", changed: 1_600_000_000) }
    private func ok(_ o: Outcome?, _ place: SourceLocation = #_sourceLocation) {
        #expect(o?.problems.isEmpty == true && o?.count == 1, "\(String(describing: o))", sourceLocation: place)
        #expect(b.leftovers.isEmpty, sourceLocation: place)
    }

    @Test func pastedBytesBecomeAFileAndUndoTakesItAway() {
        let data = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 * 7) })
        let o = b.worker.perform(.write(data, in: b.p("out"), name: "Picture.png"))
        ok(o)
        #expect(o.results == [b.p("out/Picture.png")] && FileManager.default.contents(atPath: b.p("out/Picture.png")) == data)
        #expect(o.title == "Paste “Picture.png”" && Worker.doneTitle(o.title) == "Pasted “Picture.png”")
        ok(b.worker.undo())
        #expect(b.tree("out") == ["": "folder"] && FileManager.default.contents(atPath: b.p("trash/Picture.png")) == data)
        ok(b.worker.redo())
        #expect(FileManager.default.contents(atPath: b.p("out/Picture.png")) == data)
    }
    @Test func nothingIsEverWrittenOver() {
        b.folder.file("out/Text.txt", "mine")
        let o = b.worker.perform(.write(Data("new".utf8), in: b.p("out"), name: "Text.txt"))
        ok(o)
        #expect(o.results == [b.p("out/Text 2.txt")] && b.folder.text("out/Text.txt") == "mine" && b.folder.text("out/Text 2.txt") == "new")
        // Taken in the last moment.
        let late = b.p("out/late.txt")
        b.worker.hand.beforeChange = { what in if what == "rename" { try! Data("late".utf8).write(to: URL(fileURLWithPath: late)) } }
        let refused = b.worker.perform(.write(Data("new".utf8), in: b.p("out"), name: "late.txt"))
        #expect(refused.problems == [.init(name: "late.txt", trouble: .taken)] && b.folder.text("out/late.txt") == "late", "\(refused.problems)")
        #expect(b.leftovers == [], "\(b.leftovers)")
    }
    @Test func aCopyOfATemplateIsOfNow() throws {
        b.folder.mode("templates/Letter.txt", 0o755)
        precondition(chflags(b.p("templates/Letter.txt"), UInt32(UF_IMMUTABLE)) == 0)
        defer { _ = chflags(b.p("templates/Letter.txt"), 0) }
        ok(b.worker.perform(.fromTemplate(b.p("templates/Letter.txt"), in: b.p("out"), name: "To Ada.txt")))
        var s = stat()
        #expect(lstat(b.p("out/To Ada.txt"), &s) == 0 && s.st_flags & UInt32(UF_IMMUTABLE) == 0 && s.st_mode & 0o777 == 0o755)
        #expect(s.st_mtimespec.tv_sec > 1_700_000_000 && s.st_birthtimespec.tv_sec > 1_700_000_000, "not the dates of the template")
        #expect(b.folder.text("out/To Ada.txt") == "Dear " && b.folder.text("templates/Letter.txt") == "Dear ")
        ok(b.worker.undo())
        #expect(b.tree("out") == ["": "folder"])
    }
    @Test func aTemplateThatIsGoneIsNamed() {
        let o = b.worker.perform(.fromTemplate(b.p("templates/gone"), in: b.p("out"), name: "x"))
        #expect(o.problems == [.init(name: "x", trouble: .notThere)] && b.tree("out") == ["": "folder"] && b.leftovers.isEmpty && !b.worker.canUndo)
    }
    @Test func aPlaceThatMustNotBeTouched() {
        let worker = Bench.worker(b.p("notes"), b.trash, b.p("in"))
        #expect(worker.perform(.write(Data(), in: b.p("out"), name: "x")).problems.first?.trouble == .forbidden && b.tree("out") == ["": "folder"])
    }

    /// The program ends before every single step: the new file is whole or not there.
    @Test(arguments: ["write", "template"]) func wholeOrNotAtAll(what: String) {
        for step in 1...60 {
            let b = Bench()
            b.folder.folder("out"); b.folder.file("templates/Letter.txt", "Dear ")
            let ended = CrashTests.run([b.path, b.p("notes"), b.p("trash"), "\(step)", what, "-", b.p("out"), b.p("templates/Letter.txt")])
            let again = Bench.worker(b.p("notes"), b.trash, b.path)
            _ = again.recover()
            #expect(b.leftovers.isEmpty, "step \(step): \(b.leftovers)")
            let made = b.folder.text("out/new.txt")
            #expect(made == nil || made == (what == "write" ? String(repeating: "x", count: 2_500_000) : "Dear "), "step \(step): \(made?.count ?? 0)")
            if made != nil { #expect(again.undo()?.problems == [] && b.folder.text("out/new.txt") == nil, "step \(step)") }
            #expect(b.folder.text("templates/Letter.txt") == "Dear ")
            if let ended {
                #expect(ended == 0 && made != nil && step > 4, "\(what) needs \(step) steps")
                return
            }
        }
        Issue.record("it never came to an end")
    }
}
