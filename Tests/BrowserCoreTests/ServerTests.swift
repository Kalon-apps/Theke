import Testing
@testable import BrowserCore

@Suite struct ServerTests {
    @Test func addresses() {
        for (typed, meant) in ["nas.local": "smb://nas.local", " nas.local/films ": "smb://nas.local/films", "afp://old": "afp://old", "https://cloud.example/dav": "https://cloud.example/dav"] {
            #expect(Server.address(typed)?.absoluteString == meant)
        }
        for wrong in ["", " ", "smb://", "file:///etc", "javascript://x", "two words"] { #expect(Server.address(wrong) == nil, "\(wrong)") }
        #expect(Server.withoutPassword(Server.address("smb://me:secret@nas/films")!) == "smb://me@nas/films")
    }
}
