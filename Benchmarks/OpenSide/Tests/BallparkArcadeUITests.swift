import XCTest

final class BallparkArcadeUITests: XCTestCase {
    private let target = "Juan Soto"

    private func launch(_ fixtureKey: String) throws -> XCUIApplication {
        let environment = ProcessInfo.processInfo.environment
        guard environment["MATCH_TEST_APP_ID"] == "com.nymets.metsmocap.design",
              let fixture = environment[fixtureKey], !fixture.isEmpty else {
            throw XCTSkip("Install the matching local simulator fixture and set " + fixtureKey + ".")
        }
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication(bundleIdentifier: "com.nymets.metsmocap.design")
        app.launchArguments = ["-simulate-camera", fixture, "-frames", "60"]
        app.launch()
        enterGames(app)
        return app
    }

    private func enterGames(_ app: XCUIApplication) {
        let start = app.buttons["designGetStarted"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        start.tap()
        XCTAssertTrue(app.buttons["designChallenge"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.textFields["designName"].exists)
    }

    private func openGuide(_ app: XCUIApplication) {
        app.buttons["designChallenge"].tap()
        let player = app.buttons[target]
        XCTAssertTrue(player.waitForExistence(timeout: 20))
        player.tap()
        XCTAssertTrue(app.buttons["designRecord"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.textFields["designName"].exists)
    }

    private func takeSwing(_ app: XCUIApplication) {
        app.buttons["designRecord"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        let start = app.buttons["startCameraCountdown"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["challengeParticipantPicker"].exists)
        XCTAssertTrue(app.staticTexts["arcadeGuestCapture"].exists)
        start.tap()
        XCTAssertTrue(app.staticTexts["favoriteTargetPercent"].waitForExistence(timeout: 360))
        XCTAssertTrue(app.sliders["matchOverlayScrubber"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.textFields["arcadeNickname"].exists)
    }

    private func boardRows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "designLeaderboardRow-"))
    }

    private func chooseTargetBoard(_ app: XCUIApplication) {
        let picker = app.buttons["designLeaderboardPicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 15))
        if picker.value as? String != target {
            picker.tap()
            app.buttons[target].tap()
        }
        XCTAssertEqual(picker.value as? String, target)
    }

    private func libraryCount(_ app: XCUIApplication) -> Int {
        app.buttons["designLibrary"].tap()
        XCTAssertTrue(app.navigationBars["Swing Library"].waitForExistence(timeout: 12))
        let count = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "swingLibraryEntry-")).count
        app.buttons["designBack"].tap()
        XCTAssertTrue(app.buttons["designRecord"].waitForExistence(timeout: 8))
        return count
    }

    func testGuestReplayRepeatAndConfirmedPosting() throws {
        let app = try launch("SWING_ARCADE_QUALIFIED_CLIP")
        defer { XCUIDevice.shared.orientation = .portrait }
        let nickname = "ACE" + UUID().uuidString.prefix(4)
        let canceledName = "JET" + UUID().uuidString.prefix(4)
        let savedName = "BAT" + UUID().uuidString.prefix(4)

        app.buttons["designLeaderboardTab"].tap()
        chooseTargetBoard(app)
        let startingRows = boardRows(app).count
        app.buttons["designSwingTab"].tap()
        openGuide(app)
        let startingClips = libraryCount(app)
        takeSwing(app)

        let post = app.buttons["arcadePostScore"]
        let again = app.buttons["retryFavoriteChallenge"]
        XCTAssertTrue(post.isEnabled)
        let play = app.buttons["favoriteComparisonPlay"]
        play.tap()
        XCTAssertEqual(play.label, "Pause comparison")
        play.tap()
        let save = app.buttons["arcadeSaveReplay"]
        XCTAssertTrue(save.isEnabled)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        for action in [again, save, post] {
            XCTAssertTrue(action.isHittable, action.label)
            XCTAssertTrue(app.frame.contains(action.frame), "\(action.label) at \(action.frame) spills outside \(app.frame)")
        }
        capture("Guest match and replay")
        save.tap()
        let saved = app.buttons["arcadeSavedReplay"]
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        XCTAssertFalse(saved.isEnabled, "A saved replay must not offer a second insertion.")

        post.tap()
        XCTAssertTrue(app.textFields["arcadeNickname"].waitForExistence(timeout: 8))
        app.buttons["arcadeCancelPost"].tap()
        XCTAssertTrue(again.waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["arcadePostedName"].exists)
        again.tap()
        XCTAssertTrue(app.buttons["startCameraCountdown"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts.matching(identifier: target).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["arcadeGuestCapture"].exists)
        XCTAssertFalse(app.textFields["designName"].exists)
        app.buttons["designBack"].tap()
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.buttons["designRecord"].waitForExistence(timeout: 8))
        XCTAssertEqual(libraryCount(app), startingClips + 1)
        app.buttons["designLibrary"].tap()
        let entries = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "swingLibraryEntry-"))
        let entry = entries.firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        let savedID = entry.identifier
        entry.tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.staticTexts["favoriteTargetPercent"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["arcadePostScore"].isEnabled, "Reopening an unposted guest replay must preserve its target and eligibility.")
        app.buttons["arcadeSaveReplay"].tap()
        XCTAssertTrue(app.buttons["arcadeSavedReplay"].waitForExistence(timeout: 8))
        app.buttons["matchStoryBack"].tap()
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.buttons[savedID].waitForExistence(timeout: 8))
        XCTAssertEqual(entries.count, startingClips + 1, "Saving again from the Library must reuse the original swing.")
        app.buttons["designBack"].tap()
        XCTAssertTrue(app.buttons["designRecord"].waitForExistence(timeout: 8))
        app.buttons["designLeaderboardTab"].tap()
        chooseTargetBoard(app)
        XCTAssertEqual(boardRows(app).count, startingRows, "Saving, canceling, and swinging again must not post.")

        // A different player previously selected on a shared phone must never claim the next swing.
        app.buttons["designEditProfile"].tap()
        let picker = app.buttons["designChooseProfile"]
        if picker.exists {
            picker.tap()
            app.buttons["New player"].tap()
        }
        let profile = app.textFields["designName"]
        XCTAssertTrue(profile.waitForExistence(timeout: 8))
        profile.tap()
        profile.typeText(savedName + "\n")
        app.buttons["designContinue"].tap()
        XCTAssertTrue(app.buttons["designLeaderboardPicker"].waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        enterGames(app)
        openGuide(app)
        takeSwing(app)
        let score = app.staticTexts["favoriteTargetPercent"].label
        XCTAssertTrue(score.contains("%"))
        XCTAssertFalse(app.descendants(matching: .any)["arcadePostedName"].exists)
        post.tap()
        reviewNickname(canceledName, in: app)
        verifyConfirmation(canceledName, score: score, app: app)
        app.buttons["arcadeCancelPost"].tap()
        XCTAssertTrue(post.waitForExistence(timeout: 8))
        post.tap()
        let existing = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                                        "arcadeChoosePlayer-", savedName)).firstMatch
        XCTAssertTrue(existing.waitForExistence(timeout: 8))
        existing.tap()
        verifyConfirmation(savedName, score: score, app: app)
        app.buttons["arcadeCancelPost"].tap()
        post.tap()
        reviewNickname(nickname, in: app)
        verifyConfirmation(nickname, score: score, app: app)
        capture("Confirm nickname and score")
        app.buttons["arcadeConfirmScore"].tap()
        let posted = app.descendants(matching: .any)["arcadePostedName"].firstMatch
        XCTAssertTrue(posted.waitForExistence(timeout: 10))
        XCTAssertTrue(posted.label.contains(nickname))
        XCTAssertFalse(post.exists && post.isEnabled)
        app.buttons["matchStoryBack"].tap()
        XCUIDevice.shared.orientation = .portrait
        chooseTargetBoard(app)
        func verifyBoard() {
            let rows = boardRows(app)
            XCTAssertEqual(rows.count, startingRows + 1)
            let postedRows = rows.matching(NSPredicate(format: "label CONTAINS %@", nickname))
            XCTAssertEqual(postedRows.count, 1)
            XCTAssertTrue(postedRows.firstMatch.label.contains(score))
            XCTAssertEqual(rows.matching(NSPredicate(format: "label CONTAINS %@", canceledName)).count, 0)
            XCTAssertEqual(rows.matching(NSPredicate(format: "label CONTAINS %@", savedName)).count, 0)
        }
        verifyBoard()
        capture("Confirmed Juan Soto leaderboard")
        app.terminate()
        app.launch()
        enterGames(app)
        app.buttons["designLeaderboardTab"].tap()
        chooseTargetBoard(app)
        verifyBoard()
    }

    private func reviewNickname(_ nickname: String, in app: XCUIApplication) {
        let field = app.textFields["arcadeNickname"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText(nickname + "\n")
        let review = app.buttons["arcadeReviewScore"]
        if review.exists { review.tap() }
        XCTAssertTrue(app.buttons["arcadeConfirmScore"].waitForExistence(timeout: 8))
    }

    private func verifyConfirmation(_ name: String, score: String, app: XCUIApplication) {
        let summary = app.descendants(matching: .any)["arcadePostSummary"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 8))
        for expected in [name, score, target] {
            XCTAssertTrue(summary.label.contains(expected), summary.label)
        }
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testTrackedIneligibleSwingShowsScoreAndReplayWithoutPosting() throws {
        let app = try launch("SWING_ARCADE_INELIGIBLE_CLIP")
        defer { XCUIDevice.shared.orientation = .portrait }
        openGuide(app)
        takeSwing(app)
        XCTAssertTrue(app.descendants(matching: .any)["arcadeIneligible"].exists)
        let post = app.buttons["arcadePostScore"]
        XCTAssertTrue(post.exists)
        XCTAssertFalse(post.isEnabled)
        XCTAssertTrue(app.buttons["arcadeSaveReplay"].isEnabled)
        app.buttons["retryFavoriteChallenge"].tap()
        XCTAssertTrue(app.buttons["startCameraCountdown"].waitForExistence(timeout: 15))
    }
}
