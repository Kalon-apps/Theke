import CoreGraphics
import Testing
@testable import BrowserCore

@Suite struct FlowTests {
    /// A view that was taken out of its window says that everything is seen.
    @Test func heightsWithoutAnEnd() {
        for f in [Flow(count: 5, line: 10, top: 6), Flow(count: 5, across: 3, line: 10, starts: [0, 2], heading: 4)] {
            #expect(f.items(from: 0, to: .infinity) == 0..<5 && f.items(from: 0, to: 1e300) == 0..<5 && f.items(from: 1e300, to: .infinity).isEmpty && f.item(column: 0, y: 1e300) == nil)
        }
    }
    @Test func aListIsOneItemForEachLine() {
        let f = Flow(count: 5, line: 10, top: 6)
        #expect(f.height == 56 && f.y(of: 3) == 36 && f.item(column: 0, y: 36) == 3 && f.item(column: 0, y: 5) == nil && f.item(column: 0, y: 56) == nil)
        #expect(f.items(from: 0, to: 100) == 0..<5 && f.items(from: 17, to: 30) == 1..<3 && f.items(from: 0, to: 3).isEmpty)
        #expect(f.step(from: 2, lines: 1) == 3 && f.step(from: 4, lines: 1) == 4 && f.step(from: 0, lines: -5) == 0)
    }
    @Test func aGridKeepsTheColumn() {
        // 0 1 2 / 3 4 5 / 6
        let f = Flow(count: 7, across: 3, line: 10)
        #expect(f.lines == 3 && f.column(of: 5) == 2 && f.y(of: 5) == 10 && f.item(column: 1, y: 15) == 4 && f.item(column: 1, y: 25) == nil && f.item(column: 3, y: 0) == nil)
        #expect(f.step(from: 1, lines: 1) == 4 && f.step(from: 5, lines: 1) == 6, "the last line is short")
        #expect(f.step(from: 6, lines: 1) == 6 && f.step(from: 6, lines: -1) == 3 && f.step(from: 1, lines: -1) == 1)
        #expect(f.items(from: 12, to: 14) == 3..<6 && f.items(from: 12, to: 25) == 3..<7)
    }
    @Test func groupsBeginANewLineBelowTheirHeading() {
        // heading 0..<20, then 0 1 2 / 3 ; heading 40..<60, then 4 5
        let f = Flow(count: 6, across: 3, line: 10, starts: [0, 4], heading: 20)
        #expect(f.lines == 3 && f.height == 70 && f.headingY(0) == 0 && f.headingY(1) == 40)
        #expect(f.y(of: 0) == 20 && f.y(of: 3) == 30 && f.y(of: 4) == 60 && f.column(of: 4) == 0 && f.group(of: 3) == 0 && f.group(of: 4) == 1)
        #expect(f.item(column: 0, y: 45) == nil, "a heading is no item")
        #expect(f.item(column: 1, y: 65) == 5 && f.item(column: 1, y: 35) == nil)
        #expect(f.step(from: 1, lines: 1) == 3 && f.step(from: 3, lines: 1) == 4 && f.step(from: 5, lines: -1) == 3, "keys go over headings")
        #expect(f.items(from: 0, to: 25) == 0..<3 && f.items(from: 45, to: 100) == 4..<6 && f.items(from: 35, to: 45) == 3..<4)
    }
    @Test func nothingIsNoLine() {
        let f = Flow(count: 0, across: 3, line: 10, top: 6)
        #expect(f.lines == 0 && f.items(from: 0, to: 100).isEmpty && f.item(column: 0, y: 8) == nil && f.step(from: 0, lines: 1) == 0)
    }
}
