import XCTest

final class BallparkSideDetectionUITests: XCTestCase {
    private func openSwingGuide(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["designGetStarted"].waitForExistence(timeout: 15))
        app.buttons["designGetStarted"].tap()
        if app.textFields["designName"].waitForExistence(timeout: 2) {
            app.textFields["designName"].tap()
            app.textFields["designName"].typeText("Stance test\n")
            app.buttons["designContinue"].tap()
        }
        app.buttons["designFindMatch"].tap()
    }

    func testAmbiguousSwingCanBeConfirmedWithoutRecordingAgain() throws {
        let env = ProcessInfo.processInfo.environment
        guard let fixture = env["SWING_RECOVERY_LEFT_CLIP"], !fixture.isEmpty else {
            throw XCTSkip("Supply a tracked left-handed fixture that abstains during automatic side detection.")
        }
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.nymets.metsmocap.design")
        let device = XCUIDevice.shared
        defer { device.orientation = .portrait }
        device.orientation = .portrait
        app.launchArguments = ["-simulate-camera", fixture, "-frames", "120"]
        app.launch()
        openSwingGuide(app)
        app.buttons["designRecord"].tap()
        device.orientation = .landscapeLeft
        let start = app.buttons["startCameraCountdown"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        start.tap()
        let choose = app.buttons["confirmBattingSide-L"]
        XCTAssertTrue(choose.waitForExistence(timeout: 300))
        XCTAssertTrue(app.buttons["confirmBattingSide-R"].exists)
        choose.tap()
        XCTAssertTrue(app.buttons["introClose"].waitForExistence(timeout: 180))
    }

    func testLegacySparseSwingKeepsPlayableOriginalAfterRelaunch() throws {
        let env = ProcessInfo.processInfo.environment
        guard let id = env["SWING_RECOVERY_LEGACY_ID"], !id.isEmpty else {
            throw XCTSkip("Seed a Build 2 failed capture with a sparse body track in the simulator library.")
        }
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.nymets.metsmocap.design")
        let device = XCUIDevice.shared
        device.orientation = .portrait
        let row = app.buttons["pendingBattingSide-" + id]
        func openOriginal() {
            app.launch()
            openSwingGuide(app)
            app.buttons["designLibrary"].tap()
            XCTAssertTrue(row.waitForExistence(timeout: 15))
            row.tap()
        }
        openOriginal()
        XCTAssertTrue(app.buttons["pendingSideLater"].waitForExistence(timeout: 10))
        app.buttons["pendingSideLater"].tap()
        app.terminate()
        openOriginal()
        let choose = app.buttons["confirmBattingSide-L"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
        choose.tap()
        let issue = app.staticTexts["pendingTrackingIssue"]
        XCTAssertTrue(issue.waitForExistence(timeout: 300))
        XCTAssertFalse(choose.exists)
        app.buttons["pendingSideLater"].tap()
        app.terminate()
        openOriginal()
        XCTAssertTrue(issue.waitForExistence(timeout: 10))
        XCTAssertFalse(choose.exists)
    }

    func testEachSwingReportsItsOwnBattingSideDuringTracking() throws {
        let env = ProcessInfo.processInfo.environment
        guard env["MATCH_TEST_APP_ID"] == "com.nymets.metsmocap.design",
              let left = env["SWING_SIDE_TEST_LEFT_CLIP"], !left.isEmpty,
              let right = env["SWING_SIDE_TEST_RIGHT_CLIP"], !right.isEmpty else {
            throw XCTSkip("Supply a labeled left and right camera fixture on the simulator to run this test.")
        }
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.nymets.metsmocap.design")
        let device = XCUIDevice.shared
        defer { device.orientation = .portrait }
        for (clip, expected) in [(left, "Left-handed swing"), (right, "Right-handed swing")] {
            device.orientation = .portrait
            app.launchArguments = ["-simulate-camera", clip, "-frames", "60"]
            app.launch()
            openSwingGuide(app)
            app.buttons["designRecord"].tap()
            device.orientation = .landscapeLeft
            let start = app.buttons["startCameraCountdown"]
            XCTAssertTrue(start.waitForExistence(timeout: 15))
            start.tap()
            let confirmed = app.descendants(matching: .any).matching(NSPredicate(
                format: "identifier == %@ AND label == %@", "swingProcessingBattingSide", expected)).firstMatch
            XCTAssertTrue(confirmed.waitForExistence(timeout: 210), "Loading screen should confirm \(expected)")
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = expected
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTAssertTrue(app.buttons["introClose"].waitForExistence(timeout: 300), "The swing should reach replay.")
            app.terminate()
        }
    }
}
