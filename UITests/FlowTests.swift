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
        XCTAssertTrue(app.buttons["menu"].waitForExistence(timeout: 30), app.debugDescription)
        app.buttons["menu"].tap()
        XCTAssertTrue(app.buttons["endNow"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["endNow"].tap()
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
        let end = Date().addingTimeInterval(120)
        while Date() < end {
            if pulse.exists, pulse.label.rangeOfCharacter(from: .decimalDigits) != nil { return }
            for name in ["Review", "סקירה", "בדיקה", "All Requested Data Below", "Next", "הבא", "Allow", "Done", "סיום", "אישור"] {
                let b = app.buttons[name].firstMatch
                if b.exists, b.isHittable { b.tap(); break }
            }
            sleep(2)
        }
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.lifetime = .keepAlways
        add(shot)
        XCTFail("no pulse. On the screen: " + app.debugDescription)
    }
}
