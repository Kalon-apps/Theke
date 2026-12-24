import Testing
@testable import BrowserCore

/// commands.toml: the user's own commands.
@Suite struct OwnCommandTests {
    private func parse(_ text: String) throws -> [OwnCommand] { try OwnCommand.parse(text, home: "/h", taken: KeyMap()) }

    @Test func theyAreReadInTheOrderOfTheFile() throws {
        let all = try parse("""
        # mine
        [z]
        name = "First"
        run = ["~/bin/first", "{files}"]
        key = "cmd+shift+y"
        [a]
        name = "Second"
        run = ["/bin/echo"]
        """)
        #expect(all.map(\.name) == ["First", "Second"] && all[0].program == "/h/bin/first" && all[0].key == KeyChord("cmd+shift+y") && all[1].key == nil)
        #expect(try parse("") == [])
    }
    @Test func eachNameIsOneArgumentWhateverIsInIt() throws {
        let c = OwnCommand(name: "x", run: ["/p", "--into={folder}", "{files}", "-v"])
        let hostile = ["/f/a b", "/f/$(rm x); \"y\"", "/f/{folder}", "/f/new\nline"]
        #expect(try c.arguments(files: hostile, folder: "/f/{files}") == ["--into=/f/{files}"] + hostile + ["-v"])
        #expect(try OwnCommand(name: "x", run: ["/p", "{file}.bak", "{file}{folder}"]).arguments(files: ["/{folder}"], folder: "/d") == ["/{folder}.bak", "/{folder}/d"])
    }
    @Test func itSaysWhatIsMissing() {
        let all = OwnCommand(name: "x", run: ["/p", "{files}"]), one = OwnCommand(name: "x", run: ["/p", "{file}"])
        #expect(throws: OwnCommand.Unfit(why: "choose a file first")) { try all.arguments(files: [], folder: "/") }
        #expect(throws: OwnCommand.Unfit(why: "choose a file first")) { try one.arguments(files: [], folder: "/") }
        #expect(throws: OwnCommand.Unfit(why: "it takes one file")) { try one.arguments(files: ["/a", "/b"], folder: "/") }
    }
    @Test(arguments: [
        ("x = 1", "line 1: \"x\" stands outside"),
        ("[a]\nrun = [\"/p\"]", "line 2: [a] needs a name"),
        ("[a]\nname = \"n\"\nrun = \"/p\"", "line 3: \"run\" must be a list"),
        ("[a]\nname = \"n\"\nrun = [\"echo\"]", "line 3: the program must be a whole path"),
        ("[a]\nname = \"n\"\nrun = [\"/p\", \"a={files}\"]", "line 3: \"{files}\" must stand alone"),
        ("[a]\nname = \"n\"\nrun = [\"/p\"]\nkey = \"y\"", "line 4: a key of your own needs cmd or ctrl"),
        ("[a]\nname = \"n\"\nrun = [\"/p\"]\nkey = \"alt+y\"", "line 4: a key of your own needs cmd or ctrl"),
        ("[a]\nname = \"n\"\nrun = [\"/p\"]\nkey = \"cmd+c\"", "line 4: this key is already used"),
        ("[a]\nname = \"n\"\nrun = [\"/p\"]\nshell = true", "line 4: a command has"),
    ]) func mistakesHaveTheirLine(text: String, message: String) {
        do { _ = try parse(text); Issue.record("accepted: \(text)") } catch { #expect("\(error)".hasPrefix(message), "\(error)") }
    }
}
