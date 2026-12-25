import CoreGraphics
import Testing
@testable import Browser

/// Where a menu stands. The screen counts from its lower left corner.
@Suite struct MenuPlaceTests {
    let screen = CGRect(x: 100, y: 50, width: 1000, height: 800)
    private func pointer(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: 0, height: 0) }

    @Test func itHangsFromThePointer() {
        #expect(MenuPlace.below(pointer(300, 700), CGSize(width: 200, height: 300), in: screen) == CGRect(x: 300, y: 400, width: 200, height: 300))
    }
    @Test func atTheEdgesItOpensToTheOtherSide() {
        #expect(MenuPlace.below(pointer(1050, 700), CGSize(width: 200, height: 300), in: screen).origin == CGPoint(x: 850, y: 400), "to the left")
        #expect(MenuPlace.below(pointer(300, 200), CGSize(width: 200, height: 300), in: screen).origin == CGPoint(x: 300, y: 200), "upwards")
        // The right edges of a button and its menu stand under each other, and above it the button stays in sight.
        #expect(MenuPlace.below(CGRect(x: 1000, y: 100, width: 80, height: 28), CGSize(width: 200, height: 300), in: screen).origin == CGPoint(x: 880, y: 128))
    }
    @Test func withoutRoomOnEitherSideItIsMovedAndNeverHigherThanTheScreen() {
        #expect(MenuPlace.below(pointer(300, 400), CGSize(width: 200, height: 600), in: screen) == CGRect(x: 300, y: 50, width: 200, height: 600))
        #expect(MenuPlace.below(pointer(300, 400), CGSize(width: 200, height: 5000), in: screen) == CGRect(x: 300, y: 50, width: 200, height: 800))
        #expect(screen.contains(MenuPlace.below(pointer(50, 2000), CGSize(width: 200, height: 300), in: screen)), "also for a point beside the screen")
    }
    @Test func aSubmenuStandsBesideItsEntry() {
        let entry = CGRect(x: 300, y: 500, width: 200, height: 26), size = CGSize(width: 150, height: 200)
        #expect(MenuPlace.besideEntry(entry, size, padding: 5, in: screen) == CGRect(x: 500, y: 331, width: 150, height: 200), "its first entry is as high as this one")
        #expect(MenuPlace.besideEntry(entry.offsetBy(dx: 550, dy: 0), size, padding: 5, in: screen).maxX == 850, "at the left where the screen ends")
        #expect(MenuPlace.besideEntry(entry.offsetBy(dx: 0, dy: -420), size, padding: 5, in: screen).minY == 50)
    }
    @Test func theWayToASubmenu() {
        let submenu = CGRect(x: 500, y: 300, width: 150, height: 200)
        #expect(MenuPlace.isBetween(CGPoint(x: 420, y: 470), CGPoint(x: 400, y: 490), and: submenu), "down and to the right")
        #expect(!MenuPlace.isBetween(CGPoint(x: 400, y: 470), CGPoint(x: 400, y: 490), and: submenu), "straight down")
        #expect(!MenuPlace.isBetween(CGPoint(x: 380, y: 480), CGPoint(x: 400, y: 490), and: submenu), "away from it")
        #expect(MenuPlace.isBetween(CGPoint(x: 680, y: 480), CGPoint(x: 700, y: 490), and: submenu), "one at the left")
    }
}
