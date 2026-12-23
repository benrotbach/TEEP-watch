import XCTest

/// Goes through a whole workout by tapping, like a person.
final class FlowTests: XCTestCase {
    func testWholeWorkout() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["TEEP_SCREEN"] = "start"
        app.launch()
        XCTAssertTrue(app.buttons["begin"].waitForExistence(timeout: 30))
        app.buttons["begin"].tap()
        XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 10))
        app.buttons["reps"].tap()
        for i in 1...12 {
            XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 10), "set \(i)")
            app.buttons["finish"].tap()
            if i < 12 {
                XCTAssertTrue(app.buttons["skip"].waitForExistence(timeout: 10), "rest after set \(i)")
                if i == 1 { app.buttons["more"].tap() }
                if i % 3 == 0 {
                    XCTAssertTrue(app.buttons["effort1"].waitForExistence(timeout: 5), "question after set \(i)")
                    app.buttons["effort1"].tap()
                }
                app.buttons["skip"].tap()
            }
        }
        XCTAssertTrue(app.buttons["noAnswer"].waitForExistence(timeout: 10))
        app.buttons["noAnswer"].tap()
        XCTAssertTrue(app.buttons["save"].waitForExistence(timeout: 10))
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["נשמר בשעון"].waitForExistence(timeout: 5))
    }

    func testEndingEarly() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["TEEP_SCREEN"] = "set"
        app.launch()
        XCTAssertTrue(app.buttons["menu"].firstMatch.waitForExistence(timeout: 30), app.debugDescription)
        app.buttons["menu"].firstMatch.tap()
        XCTAssertTrue(app.buttons["endNow"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["endNow"].tap()
        // The exercise that was cut short is asked about too, before the summary.
        XCTAssertTrue(app.buttons["noAnswer"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["noAnswer"].tap()
        XCTAssertTrue(app.buttons["save"].waitForExistence(timeout: 10), app.debugDescription)
    }
}

/// The real measuring: asks for permission, starts a workout and waits for a pulse. The simulator makes the pulse up.
final class MeasureTests: XCTestCase {
    func testPulseArrives() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["begin"].waitForExistence(timeout: 30))
        app.buttons["begin"].tap()
        let pulse = app.descendants(matching: .any)["pulse"].firstMatch
        var step = 0
        func look() {
            step += 1
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "step\(step)"
            shot.lifetime = .keepAlways
            add(shot)
        }
        func press(_ y: Double) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)).tap()
            sleep(3)
            look()
        }
        func arrived(_ seconds: Double) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if pulse.exists, pulse.label.rangeOfCharacter(from: .decimalDigits) != nil { return true }
                sleep(1)
            }
            return false
        }
        // Apple's permission window belongs to another process, so it is pressed by place: review, then allow and go on, twice.
        sleep(8)
        look()
        press(0.885)
        for _ in 1...2 {
            press(0.5)
            app.swipeUp()
            app.swipeUp()
            press(0.885)
        }
        if arrived(45) { return }
        look()
        let windows = XCUIApplication(bundleIdentifier: "com.apple.Carousel").debugDescription
        XCTFail("no pulse. On the screen: " + app.debugDescription + "\nSystem: " + windows)
    }
}
