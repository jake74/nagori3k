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
        playTraced("-env", "NUANCE_TOUCHES=100-400:300,250>390,250>390,250>390,250;100-400:-135,-105")
        sleep(8)
        shot("steering")
        pause.tap()
        XCTAssert(app.buttons["Continue"].waitForExistence(timeout: 5))
        shot("paused-steering")
        app.buttons["Continue"].tap()
        sleep(5)
        shot("after-pause")
    }

    /// Presses the test controller (TestController.swift; needs a build with TEST_TOUCHES).
    func pad(_ events: String...) {
        for event in events {
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("gg.dekiru.nagori3k.test." + event as CFString), nil, nil, true)
            usleep(150_000)
        }
    }

    func option(_ name: String) -> XCUIElement { app.buttons[name] }
    /// Moves the list a little at a time: a real swipe jumps over rows, or closes the sheet.
    func scroll(_ by: Double) {
        let from = app.collectionViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.13, dy: by > 0 ? 0.4 : 0.85))
        from.press(forDuration: 0.01, thenDragTo: from.withOffset(CGVector(dx: 0, dy: by)), withVelocity: .slow, thenHoldForDuration: 0.3)
    }
    /// Scrolls the options down until it can be tapped, clear of the edge.
    func find(_ element: XCUIElement) -> XCUIElement {
        let list = app.collectionViews.firstMatch.frame
        for _ in 0..<120 where !(element.exists && element.isHittable && element.frame.maxY < list.maxY - 20) { scroll(-120) }
        XCTAssert(element.exists && element.isHittable, "\(element)")
        return element
    }
    /// Back to the top, on the Game tab.
    func top() {
        app.buttons["Done"].tap()
        XCTAssert(app.buttons["Done"].waitForNonExistence(timeout: 5))
        app.buttons["Options"].tap()
        XCTAssert(app.buttons["Done"].waitForExistence(timeout: 5))
    }
    func perGame() { app.buttons["Per Game"].tap(); XCTAssert(app.staticTexts["Tempest 3000"].firstMatch.waitForExistence(timeout: 5)) }
    func turnOver(_ name: String) { find(app.switches[name]).switches.firstMatch.tap() }

    /// From the library, both ways up.
    func testOptions() {
        for (name, way) in [("portrait", UIDeviceOrientation.portrait), ("landscape", .landscapeLeft)] {
            XCUIDevice.shared.orientation = way
            sleep(1)
            app.buttons["Options"].tap()
            XCTAssert(app.buttons["Done"].waitForExistence(timeout: 5))
            let step = -app.collectionViews.firstMatch.frame.height * 0.55
            for page in 1...2 { shot("options-\(name)-game-\(page)"); scroll(step) }
            top()
            app.buttons["Controls"].tap()
            for page in 1...5 { shot("options-\(name)-controls-\(page)"); scroll(step) }
            top()
            perGame()
            for page in 1...7 { shot("options-\(name)-pergame-\(page)"); scroll(step) }
            app.buttons["Done"].tap()
            XCTAssert(app.buttons["Done"].waitForNonExistence(timeout: 5))
        }
    }

    /// A drag that starts on a choice scrolls and chooses nothing.
    func testLicences() {
        app.buttons["Options"].tap()
        find(app.buttons["Licences"]); shot("options-about")
        app.buttons["Licences"].tap()
        XCTAssert(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Mike Perry' AND label CONTAINS 'Nuance development team'")).firstMatch.waitForExistence(timeout: 5))
        shot("licences")
    }

    func testScrollingChoosesNothing() {
        app.buttons["Options"].tap()
        perGame()
        let chip = option("Speed of the processors, Console pace"), usual = option("Speed of the processors, Default (1×)")
        XCTAssert(chip.waitForExistence(timeout: 5))
        usual.tap()
        for velocity in [XCUIGestureVelocity.slow, .default, .fast] {
            let from = chip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.01, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -200)), withVelocity: velocity, thenHoldForDuration: 0)
            sleep(1); top(); perGame()
            XCTAssert(find(usual).isSelected)
        }
        app.swipeUp(); top(); perGame()
        XCTAssert(find(usual).isSelected)
    }

    /// Choosing, and going back to the defaults; what is stored outlives the app.
    func testOptionsAreKept() {
        func isOn(_ name: String) -> Bool { find(option(name)).isSelected }
        app.buttons["Options"].tap()
        perGame()
        option("Speed of the processors, Default (1×)").tap() // an earlier run may have been cut short
        option("Frame rate limit, Default (24)").tap()
        option("Frame rate limit, 20").tap()
        XCTAssert(isOn("Frame rate limit, 20"))
        option("Speed of the processors, Console pace").tap()
        XCTAssertFalse(option("Frame rate limit, 30").isEnabled)
        shot("options-console-pace")
        app.terminate(); app.launch()
        app.buttons["Options"].tap()
        perGame()
        XCTAssert(isOn("Speed of the processors, Console pace"))
        option("Speed of the processors, Default (1×)").tap()
        XCTAssert(isOn("Frame rate limit, 20"))
        option("Frame rate limit, Default (24)").tap()
        XCTAssert(isOn("Frame rate limit, Default (24)"))
        sleep(2) // for it to be stored
    }

    /// During a game: the picture, the frame rate, the controls and deleting the scores, from the pause menu.
    func testOptionsDuringPlay() {
        tile.tap()
        waitUntilRunning()
        XCUIDevice.shared.orientation = .landscapeLeft // as the game is, or drags go astray on an iPad
        sleep(3)
        func open() { pause.tap(); XCTAssert(app.buttons["Options"].waitForExistence(timeout: 5)); app.buttons["Options"].tap(); XCTAssert(app.buttons["Done"].waitForExistence(timeout: 5)) }
        func done() { app.buttons["Done"].tap(); XCTAssert(app.buttons["Continue"].waitForExistence(timeout: 5)); app.buttons["Continue"].tap(); XCTAssert(pause.waitForExistence(timeout: 5)); sleep(3) }
        open()
        turnOver("Stretch to fill the screen"); turnOver("Scanlines"); turnOver("Show the frame rate")
        turnOver("Play sound in Silent Mode")
        top(); perGame()
        find(option("Frame rate limit, 20")).tap()
        done(); shot("stretched-with-rate")
        open(); perGame()
        find(option("Frame rate limit, Default (24)")).tap()
        find(app.buttons["Delete high scores…"]).tap()
        XCTAssert(app.alerts.buttons["Cancel"].waitForExistence(timeout: 5)); shot("delete-scores")
        app.alerts.buttons["Delete"].tap()
        sleep(1); top()
        turnOver("Stretch to fill the screen"); turnOver("Scanlines"); turnOver("Show the frame rate"); turnOver("Play sound in Silent Mode"); top()
        app.buttons["Controls"].tap()
        turnOver("Auto-fire"); top(); perGame()
        turnOver("Steer with the spinner on the screen")
        done(); shot("no-spinner-auto-fire")
        open()
        app.buttons["Controls"].tap()
        turnOver("Auto-fire"); top(); perGame()
        turnOver("Steer with the spinner on the screen")
        done(); shot("spinner-again")
    }

    // For ios/test-scores.sh, which puts a table there first and looks at the file afterwards.
    func deleteScores() {
        app.buttons["Options"].tap()
        perGame()
        find(app.buttons["Delete high scores…"]).tap()
        app.alerts.buttons["Delete"].tap()
        app.buttons["Done"].tap()
        XCTAssert(app.buttons["Done"].waitForNonExistence(timeout: 5))
    }
    func pauseInPlay() { tile.tap(); waitUntilRunning(); XCUIDevice.shared.orientation = .landscapeLeft; sleep(8); pause.tap(); XCTAssert(app.buttons["Continue"].waitForExistence(timeout: 5)) }
    func leave() { app.buttons["Back to library"].tap(); XCTAssert(tile.waitForExistence(timeout: 5)) }

    func testScoresKept() { pauseInPlay(); leave() }
    func testScoresDeletedInLibrary() { deleteScores(); pauseInPlay(); leave() }
    func testScoresDeletedThenLeft() { pauseInPlay(); deleteScores(); leave() }
    func testScoresDeletedThenPlayed() {
        pauseInPlay(); deleteScores()
        app.buttons["Continue"].tap()
        XCTAssert(pause.waitForExistence(timeout: 5)); sleep(8)
        pause.tap(); XCTAssert(app.buttons["Continue"].waitForExistence(timeout: 5)); leave()
    }

    /// The pause menu, the mapping, the controls going and coming, and unplugging, by the test controller.
    func testController() throws {
        pad("connect")
        app.buttons["Options"].tap()
        app.buttons["Controls"].tap()

        _ = find(option("Up, D-pad Up"))
        try XCTSkipIf(app.staticTexts["No controller connected"].exists, "needs a build made with TEST_TOUCHES")
        find(option("NUON, Select / Create")).tap()
        shot("mapping-waits")
        pad("l3.1", "l3.0")
        XCTAssert(option("NUON, L3").waitForExistence(timeout: 3))
        shot("mapping-done")
        find(option("Reset to defaults")).tap()
        XCTAssert(option("NUON, Select / Create").waitForExistence(timeout: 3))
        app.buttons["Done"].tap()

        tile.tap()
        XCTAssert(app.staticTexts["Starting…"].waitForNonExistence(timeout: 20))
        XCTAssertFalse(pause.exists)
        sleep(2); shot("controller-playing")
        option("Show the touch controls").tap()
        XCTAssert(pause.waitForExistence(timeout: 3)); shot("controls-back")
        pad("a.1", "a.0")
        XCTAssert(pause.waitForNonExistence(timeout: 3))
        pad("menu.1", "options.1", "menu.0", "options.0")
        XCTAssert(app.buttons["Continue"].waitForExistence(timeout: 5))
        pad("down.1", "down.0", "down.1", "down.0"); shot("controller-menu")
        pad("a.1", "a.0")
        XCTAssert(app.buttons["Done"].waitForExistence(timeout: 5))
        sleep(1)
        pad("b.1", "b.0")
        XCTAssert(app.buttons["Done"].waitForNonExistence(timeout: 5))
        pad("b.1", "b.0")
        XCTAssert(app.buttons["Continue"].waitForNonExistence(timeout: 5))
        sleep(1)
        pad("a.1", "disconnect")
        XCTAssert(app.buttons["Continue"].waitForExistence(timeout: 5))
        app.buttons["Continue"].tap()
        XCTAssert(pause.waitForExistence(timeout: 5)); shot("after-unplugging")
        pad("connect", "a.0", "a.1", "a.0", "menu.1", "options.1", "menu.0", "options.0", "down.1", "down.0", "down.1", "down.0", "down.1", "down.0", "a.1", "a.0")
        XCTAssert(tile.waitForExistence(timeout: 5))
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
