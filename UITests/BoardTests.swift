import XCTest

final class BoardTests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ demo: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo", demo]
        app.launch()
        XCTAssert(app.otherElements["board"].waitForExistence(timeout: 20))
    }

    private func square(_ name: String) -> XCUICoordinate {
        let u = Array(name.utf8)
        return app.otherElements["board"].coordinate(withNormalizedOffset:
            CGVector(dx: (Double(u[0] - 97) + 0.5) / 8, dy: (7.5 - Double(u[1] - 49)) / 8))
    }
    private func tap(_ a: String, _ b: String) { square(a).tap(); square(b).tap() }
    private func drag(_ a: String, _ b: String) { square(a).press(forDuration: 0.1, thenDragTo: square(b)) }
    private func piece(_ label: String) -> XCUIElement { app.descendants(matching: .any)[label].firstMatch }
    private func see(_ label: String) { XCTAssert(piece(label).waitForExistence(timeout: 5), label) }

    func testTapDragIllegalAndUndo() {
        launch("none")
        XCTAssertEqual(app.otherElements["board"].frame.width, app.frame.width, accuracy: 2)
        tap("e2", "e4"); see("White pawn e4")
        drag("e7", "e5"); see("Black pawn e5")
        drag("f1", "f5"); see("White bishop f1")
        tap("g1", "g3"); see("White knight g1")
        drag("g1", "f3"); see("White knight f3")
        // Every move ends up rated: the card for the last move shows a rating.
        let rated = NSPredicate(format: "label CONTAINS 'Nf3' AND label CONTAINS 'move'")
        XCTAssert(app.staticTexts.matching(rated).firstMatch.waitForExistence(timeout: 40))
        XCTAssert(app.staticTexts["Nf3  Book move"].exists)
        app.buttons["Undo"].tap(); see("White knight g1")
        app.buttons["Back"].tap(); see("Black pawn e7")
        app.buttons["Next"].tap(); see("Black pawn e5")
    }

    /// With the position already scanned, the rating is there as soon as the move is.
    func testRatingIsInstant() {
        launch("e2e4,e7e5,f1c4,b8c6,d1h5")
        sleep(12)
        tap("g8", "f6")
        XCTAssert(app.staticTexts["Nf6  Blunder"].waitForExistence(timeout: 1.5))
    }

    func testPromotion() {
        launch("e2e4,d7d5,e4d5,c7c6,d5c6,g8f6,c6b7,h7h6")
        tap("b7", "a8")
        XCTAssert(app.buttons["Promote to queen"].waitForExistence(timeout: 5))
        app.buttons["Promote to queen"].tap(); see("White queen a8")
    }

    func testCastlingByDrag() {
        launch("e2e4,e7e5,g1f3,b8c6,f1c4,g8f6")
        drag("e1", "g1"); see("White king g1"); see("White rook f1")
    }

    private func moveIsVisible(_ san: String) {
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", san)).firstMatch
        XCTAssert(row.waitForExistence(timeout: 5), san)
        expectation(for: NSPredicate { _, _ in row.frame.maxY <= self.app.buttons["Undo"].frame.minY }, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
    }

    func testMoveListFollowsTheGame() {
        launch("e2e4,e7e5,g1f3,d7d6,f1c4,c8g4,b1c3,g7g6,f3e5,g4d1")
        moveIsVisible("Bxd1")
        tap("c4", "f7"); moveIsVisible("Bxf7+")
        tap("e8", "e7"); tap("c3", "d5"); moveIsVisible("Nd5#")
    }
}
