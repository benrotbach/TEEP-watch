import XCTest

/// Goes through a whole workout by tapping, like a person.
final class FlowTests: XCTestCase {
    func testWholeWorkout() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["TEEP_SCREEN"] = "start"
        app.launch()
        XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 30))
        app.buttons["reps"].tap()
        for i in 1...12 {
            XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 10), "set \(i)")
            app.buttons["finish"].tap()
            if i < 12 {
                XCTAssertTrue(app.buttons["skip"].waitForExistence(timeout: 10), "rest after set \(i)")
                if i == 1 { app.buttons["more"].tap() }
                app.buttons["skip"].tap()
            }
        }
        XCTAssertTrue(app.buttons["save"].waitForExistence(timeout: 10))
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["נשמר בשעון"].waitForExistence(timeout: 5))
    }
}
