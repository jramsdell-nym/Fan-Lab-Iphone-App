import XCTest

final class BallparkDesignUITests: XCTestCase {
    func testWelcomeGamesNativeCaptureAndOptionalProfile() throws {
        let bundle = ProcessInfo.processInfo.environment["MATCH_TEST_APP_ID"]
        guard bundle == "com.nymets.metsmocap.design" else {
            throw XCTSkip("The Ballpark design screens are exclusive to MetsMocap Design.")
        }
        continueAfterFailure = false
        let device = XCUIDevice.shared
        device.orientation = .portrait
        defer { device.orientation = .portrait }
        let app = XCUIApplication(bundleIdentifier: "com.nymets.metsmocap.design")
        app.launch()
        let started = app.buttons["designGetStarted"]
        XCTAssertTrue(started.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["startCameraCountdown"].exists)
        capture("01 Welcome")
        started.tap()

        let challenge = app.buttons["designChallenge"]
        let find = app.buttons["designFindMatch"]
        XCTAssertTrue(challenge.waitForExistence(timeout: 10))
        XCTAssertFalse(app.textFields["designName"].exists)
        XCTAssertTrue(find.isHittable)
        capture("03 Pick a Game")
        challenge.tap()
        let player = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'designPlayer-' AND label == 'Francisco Lindor'")).firstMatch
        XCTAssertTrue(player.waitForExistence(timeout: 25))
        let soto = app.buttons["Juan Soto"]
        XCTAssertTrue(soto.isHittable)
        XCTAssertGreaterThan(soto.frame.minX, player.frame.minX)
        XCTAssertEqual(soto.frame.minY, player.frame.minY, accuracy: 1)
        capture("04 Player roster")
        player.tap()

        let record = app.buttons["designRecord"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        capture("05 Swing capture guide")
        record.tap()
        XCTAssertTrue(app.staticTexts["Turn your phone sideways"].waitForExistence(timeout: 10))
        capture("06 Rotate to record")
        device.orientation = .landscapeLeft
        let countdown = app.buttons["startCameraCountdown"]
        XCTAssertTrue(countdown.waitForExistence(timeout: 12))
        XCTAssertTrue(countdown.isHittable)
        XCTAssertTrue(app.frame.contains(countdown.frame))
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertTrue(app.staticTexts["Francisco Lindor"].exists)
        XCTAssertFalse(app.staticTexts["captureProfileSide"].exists)
        XCTAssertFalse(app.buttons["captureQuickLHH"].exists)
        XCTAssertFalse(app.buttons["captureQuickRHH"].exists)
        capture("07 Landscape native camera")
        app.buttons["operatorSettingsButton"].tap()
        XCTAssertTrue(app.buttons["closeCaptureSettings"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["captureHitterSide"].exists)
        app.buttons["closeCaptureSettings"].tap()
        XCTAssertFalse(app.buttons["challengeParticipantPicker"].exists)
        XCTAssertFalse(app.textFields["challengeNickname"].exists)

        app.buttons["designBack"].tap()
        device.orientation = .portrait
        XCTAssertTrue(record.waitForExistence(timeout: 8))
        app.buttons["designBack"].tap()
        XCTAssertTrue(player.waitForExistence(timeout: 8))
        app.buttons["designBack"].tap()
        XCTAssertTrue(find.waitForExistence(timeout: 8))
        find.tap()
        let library = app.buttons["designLibrary"]
        XCTAssertTrue(library.waitForExistence(timeout: 8))
        library.tap()
        XCTAssertTrue(app.navigationBars["Swing Library"].waitForExistence(timeout: 12))
        capture("08 Native swing library")
        app.buttons["designBack"].tap()
        XCTAssertTrue(library.waitForExistence(timeout: 8))

        app.buttons["designLeaderboardTab"].tap()
        let picker = app.buttons["designLeaderboardPicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 12))
        picker.tap()
        app.buttons["Juan Soto"].tap()
        XCTAssertEqual(picker.value as? String, "Juan Soto")
        capture("09 On-device leaderboard")
        app.buttons["designSwingTab"].tap()
        XCTAssertTrue(library.waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(started.waitForExistence(timeout: 10))
        started.tap()
        XCTAssertTrue(find.waitForExistence(timeout: 8), "Returning fans go directly to game selection.")
        app.buttons["designEditProfile"].tap()
        let nameField = app.textFields["designName"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        if !app.buttons["designContinue"].isEnabled {
            nameField.tap()
            nameField.typeText("Design QA\n")
        }
        let nickname = try XCTUnwrap(nameField.value as? String)
        XCTAssertFalse(app.buttons["designLeft"].exists)
        XCTAssertFalse(app.buttons["designRight"].exists)
        XCTAssertFalse(app.buttons["designSwitch"].exists)
        XCTAssertFalse(app.pickerWheels.firstMatch.exists)
        app.buttons["designContinue"].tap()
        XCTAssertTrue(find.waitForExistence(timeout: 8))
        app.buttons["designEditProfile"].tap()
        XCTAssertEqual(nameField.value as? String, nickname)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
