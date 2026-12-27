import XCTest

/// Goes through the app by its own buttons, in a simulator that ios/test.sh
/// prepares: Tempest 3000 is in the library, and "Another game.iso", a huge
/// empty one, is in the Files app. Pictures of every screen go to $SHOTS.
final class UITests: XCTestCase {
    let app = XCUIApplication()
    var tile: XCUIElement { app.buttons["Tempest 3000"] }
    var pause: XCUIElement { app.buttons["Pause"] }

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-log", "ui-" + name.filter(\.isLetter), "-volume", "0"]
        app.launch()
    }

    func shot(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SHOTS"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder + "/" + name + ".png"))
    }

    /// The buttons over the picture are there while the game loads too; the "Starting" sign is not once it runs.
    func waitUntilRunning() {
        XCTAssert(pause.waitForExistence(timeout: 10))
        XCTAssert(app.staticTexts["Starting…"].waitForNonExistence(timeout: 20))
    }

    func testPlayPauseAndBack() {
        shot("library")
        for round in 1...6 {
            XCTAssert(tile.waitForExistence(timeout: 5))
            tile.tap()
            if round == 1 { shot("starting") }
            waitUntilRunning()
            sleep(6)
            if round == 1 { shot("playing") }
            pause.tap()
            XCTAssert(app.buttons["Continue"].waitForExistence(timeout: 5))
            if round == 1 { sleep(1); shot("paused") }
            app.buttons["Continue"].tap()
            XCTAssert(pause.waitForExistence(timeout: 5))
            sleep(2)
            pause.tap()
            app.buttons["Back to library"].tap()
        }
        XCTAssert(tile.waitForExistence(timeout: 5))
    }

    func testBackWhileStarting() {
        for _ in 1...5 {
            tile.tap()
            XCTAssert(pause.waitForExistence(timeout: 5))
            pause.tap()
            app.buttons["Back to library"].tap()
            XCTAssert(tile.waitForExistence(timeout: 5))
        }
        tile.tap()
        waitUntilRunning()
    }

    func testAwayAndBack() {
        tile.tap()
        waitUntilRunning()
        for round in 1...6 {
            sleep(4)
            XCUIDevice.shared.press(.home)
            sleep(round == 6 ? 40 : 5)
            app.activate()
            XCTAssert(app.buttons["Continue"].waitForExistence(timeout: 10))
            app.buttons["Continue"].tap()
            XCTAssert(pause.waitForExistence(timeout: 5))
        }
        sleep(4)
    }

    /// Starts again with a trace of the claw in the log (docs/ios-app.md),
    /// the knob in its first place and no scores kept.
    func playTraced(_ more: String...) {
        app.terminate()
        app.launchArguments += ["-touchKnob", "none", "-option", "nuance_t3k_high_scores=do not keep", "-env", "NUANCE_T3K_TRACE=1,100000"] + more
        app.launch()
        tile.tap()
        waitUntilRunning()
    }

    /// The controls by a real finger, which XCTest has one of: START and A into a game, then two strokes.
    func testTouchControls() {
        playTraced()
        let size = app.frame.size, corner = app.coordinate(withNormalizedOffset: .zero)
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { corner.withOffset(CGVector(dx: x < 0 ? size.width + x : x, dy: y < 0 ? size.height + y : y)) }
        let side = pause.frame.midX - 38, bottom = size.width > 1000 ? 20.0 : 21.0 // the safe area
        let a = at(-side - 100, -bottom - 100), start = at(-side - 54, pause.frame.midY)
        sleep(3); start.press(forDuration: 0.2); sleep(2); start.press(forDuration: 0.2); sleep(4)
        for _ in 1...28 { a.press(forDuration: 0.2) }
        at(300, 250).press(forDuration: 0.05, thenDragTo: at(390, 250), withVelocity: .fast, thenHoldForDuration: 0.5)
        shot("steered"); sleep(2)
        at(300, 250).press(forDuration: 0.05, thenDragTo: at(210, 250), withVelocity: .fast, thenHoldForDuration: 0.5)
        sleep(2)
        shot("steered-back")
    }

    /// Needs a build with TEST_TOUCHES: a thumb steers and A is held throughout while Pause is tapped. Afterwards
    /// the stick must be centred and A up although the fingers never lifted.
    func testPauseWhileSteering() {
        playTraced("-env", "NUANCE_TOUCHES=100-400:300,250>390,250>390,250>390,250;100-400:-159,-121")
        sleep(8)
        shot("steering")
        pause.tap()
        XCTAssert(app.buttons["Continue"].waitForExistence(timeout: 5))
        shot("paused-steering")
        app.buttons["Continue"].tap()
        sleep(5)
        shot("after-pause")
    }

    func testAddCancelAndDelete() {
        let add = app.buttons["Add a game"].firstMatch
        func choose() {
            add.tap()
            let file = app.cells.containing(NSPredicate(format: "label CONTAINS 'Another game'")).firstMatch
            if !file.waitForExistence(timeout: 8) { app.buttons["Browse"].firstMatch.tap(); XCTAssert(file.waitForExistence(timeout: 8)) }
            shot("picker")
            file.tap()
            let open = app.buttons["Open"].firstMatch
            if open.waitForExistence(timeout: 2) { open.tap() }
        }
        choose()
        XCTAssert(app.buttons["Cancel"].waitForExistence(timeout: 5))
        shot("adding")
        app.buttons["Cancel"].tap()
        XCTAssert(app.staticTexts["Adding Another game"].waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Another game"].exists)

        choose()
        let other = app.buttons["Another game"]
        XCTAssert(other.waitForExistence(timeout: 120))
        shot("added")
        // An image with nothing on it: back in the library, with a line that says so.
        other.tap()
        XCTAssert(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'could not be started'")).firstMatch.waitForExistence(timeout: 30))
        shot("not-started")

        other.press(forDuration: 1.2)
        XCTAssert(app.buttons["Delete…"].waitForExistence(timeout: 5))
        shot("menu")
        app.buttons["Delete…"].tap()
        XCTAssert(app.buttons["Delete"].waitForExistence(timeout: 5))
        shot("delete")
        app.buttons["Delete"].tap()
        XCTAssert(other.waitForNonExistence(timeout: 5))
    }
}
