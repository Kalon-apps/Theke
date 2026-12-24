import TestFolders
import Testing
@testable import BrowserCore

@Suite struct WrittenPathTests {
    @Test func capitalsAsOnTheDisk() throws {
        let t = TestFolder()
        t.file("Notes/Äpfel/Read Me.txt"); t.link("Way", to: t.path + "/Notes")
        #expect(AskDisk.written(t.path + "/notes/äpfel/read me.TXT") == t.path + "/Notes/Äpfel/Read Me.txt")
        #expect(AskDisk.written(t.path + "/way/äpfel") == t.path + "/Way/Äpfel", "a link stays a link")
        #expect(AskDisk.written(t.path + "/Notes/none") == t.path + "/Notes/none")
        #expect(AskDisk.written(t.path) == t.path)
    }
}
