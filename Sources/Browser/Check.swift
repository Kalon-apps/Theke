import BrowserCore
import Foundation

/// `--check`: reads the settings and the colours and says what is wrong, without a window.
enum Check {
    static func run(_ surroundings: Surroundings) -> Bool {
        func check(_ path: String, _ parse: (String) throws -> Void) -> Bool {
            Fence.check(path)
            guard let data = FileManager.default.contents(atPath: path) else { print("\(path): not there, the usual values count"); return true }
            do { try parse(String(decoding: data, as: UTF8.self)) } catch let error as Mistakes {
                for m in error.all { print("\(path):\(m.line): \(m.message)") }
                return false
            } catch { print("\(path): \(error)"); return false }
            print("\(path): right")
            return true
        }
        let config = check(surroundings.configFile) { _ = try Settings.parse($0) }
        let colors = check(surroundings.colorsFile) { _ = try ColorChoice.parse($0) }
        let keys = (try? Settings.parse(String(decoding: FileManager.default.contents(atPath: surroundings.configFile) ?? Data(), as: UTF8.self)))?.keyMap
        let commands = check(surroundings.commandsFile) { _ = try OwnCommand.parse($0, home: surroundings.home, taken: keys ?? KeyMap()) }
        return config && colors && commands
    }
}
