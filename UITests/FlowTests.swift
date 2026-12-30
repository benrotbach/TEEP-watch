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
        var lost: [Int] = []
        // what happened to the presses is always written down, also when all is well
        defer {
            let note = XCTAttachment(string: "PRESSES that did nothing: \(lost.isEmpty ? "none" : "sets \(lost)")")
            note.lifetime = .keepAlways
            add(note)
        }
        for i in 1...12 {
            XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 10), "set \(i), the app is in state \(app.state.rawValue)")
            app.buttons["finish"].tap()
            // On a slow simulator a press may dim the button and do nothing. A person presses again, and that has to work.
            if i < 12, !app.buttons["skip"].waitForExistence(timeout: 6), app.buttons["finish"].exists {
                lost.append(i)
                XCTAssertLessThan(lost.count, 2, "presses that did nothing: sets \(lost)")
                app.buttons["finish"].tap()
            }
            if i < 12 {
                XCTAssertTrue(app.buttons["skip"].waitForExistence(timeout: 10), "rest after set \(i), the app is in state \(app.state.rawValue)")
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
        XCTAssertTrue(app.staticTexts["כבר בוצע היום"].waitForExistence(timeout: 5))
    }

    func testOneMoreSet() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["TEEP_SCREEN"] = "set"
        app.launch()
        XCTAssertTrue(app.buttons["menu"].firstMatch.waitForExistence(timeout: 30), app.debugDescription)
        app.buttons["menu"].firstMatch.tap()
        XCTAssertTrue(app.buttons["addSet"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["addSet"].tap()
        XCTAssertTrue(sets(app, 4), app.debugDescription)
        app.buttons["dropSet"].tap()
        XCTAssertTrue(sets(app, 3), app.debugDescription)
        XCTAssertTrue(app.buttons["endNow"].isHittable, app.debugDescription)
        app.buttons["pickExercise"].tap()
        XCTAssertTrue(app.buttons["go1"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["go1"].tap()
        XCTAssertTrue(shows(app, "חתירה בכבל בישיבה"), app.debugDescription)
    }

    /// From chest to back and to chest again, on the set and during the rest.
    func testChooseExercise() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["TEEP_SCREEN"] = "set"
        app.launch()
        XCTAssertTrue(app.buttons["exercise"].waitForExistence(timeout: 30), app.debugDescription)
        app.buttons["exercise"].tap()
        XCTAssertTrue(app.buttons["go1"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["go1"].tap()
        XCTAssertTrue(shows(app, "חתירה בכבל בישיבה"), app.debugDescription)
        app.buttons["finish"].tap()
        XCTAssertTrue(app.buttons["skip"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["exercise"].tap()
        XCTAssertTrue(app.buttons["go0"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["go0"].tap()
        XCTAssertTrue(shows(app, "לחיצת חזה במכונה"), app.debugDescription)
        app.buttons["skip"].tap()
        XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "סט 2 מתוך 3")).firstMatch.exists || app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "סט 2 מתוך 3")).firstMatch.exists, app.debugDescription)
        XCTAssertTrue(app.buttons["weight"].label.contains("60"), app.debugDescription)
    }

    /// From the machine to a bar for the set that comes, and back during the rest.
    func testOtherEquipment() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["TEEP_SCREEN"] = "set"
        app.launch()
        XCTAssertTrue(app.buttons["exercise"].waitForExistence(timeout: 30), app.debugDescription)
        app.buttons["exercise"].tap()
        XCTAssertTrue(app.buttons["equipment"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["equipment"].tap()
        XCTAssertTrue(app.buttons["equip0"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["equip0"].tap()
        XCTAssertTrue(shows(app, "לחיצת חזה עם מוט"), app.debugDescription)
        XCTAssertTrue(app.buttons["weight"].label.contains("50"), app.debugDescription)
        app.buttons["finish"].tap()
        XCTAssertTrue(app.buttons["skip"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["exercise"].tap()
        XCTAssertTrue(app.buttons["equipment"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["equipment"].tap()
        XCTAssertTrue(app.buttons["equip0"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["equip0"].tap()
        XCTAssertTrue(shows(app, "לחיצת חזה במכונה"), app.debugDescription)
        app.buttons["skip"].tap()
        XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["weight"].label.contains("60"), app.debugDescription)
    }

    private func shows(_ app: XCUIApplication, _ name: String) -> Bool {
        app.buttons.matching(NSPredicate(format: "identifier == 'exercise' AND label CONTAINS %@", name)).firstMatch.waitForExistence(timeout: 10)
    }

    /// Another workout than the one of today: from the list to the summary, and back to the first screen.
    func testAnotherWorkout() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["TEEP_SCREEN"] = "otherflow"
        app.launch()
        for ending in ["whole", "nothing done"] {
            XCTAssertTrue(app.buttons["other"].waitForExistence(timeout: 30), app.debugDescription)
            XCTAssertFalse(app.buttons["begin"].exists)
            app.buttons["other"].tap()
            XCTAssertTrue(app.buttons["pickB"].waitForExistence(timeout: 10), app.debugDescription)
            app.buttons["pickB"].tap()
            XCTAssertTrue(app.buttons["beginOther"].waitForExistence(timeout: 10), app.debugDescription)
            app.buttons["beginOther"].tap()
            XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 10), app.debugDescription)
            if ending == "whole" {
                app.buttons["finish"].tap()
                XCTAssertTrue(app.buttons["noAnswer"].waitForExistence(timeout: 10), app.debugDescription)
                app.buttons["noAnswer"].tap()
                XCTAssertTrue(app.buttons["save"].waitForExistence(timeout: 10), app.debugDescription)
                app.buttons["save"].tap()
            } else {
                app.buttons["menu"].firstMatch.tap()
                XCTAssertTrue(app.buttons["endNow"].waitForExistence(timeout: 10), app.debugDescription)
                app.buttons["endNow"].tap()
            }
        }
        XCTAssertTrue(app.buttons["other"].waitForExistence(timeout: 10), app.debugDescription)
    }

    /// A plank with the clock: once to the end, once stopped, once called off. Then an exercise from the list.
    func testHoldAndAdd() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["TEEP_SCREEN"] = "holdflow"
        app.launch()
        XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 30), app.debugDescription)
        app.buttons["finish"].tap()
        XCTAssertTrue(app.buttons["cancelHold"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["cancelHold"].tap()
        XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["finish"].tap()
        // five seconds to get ready and five to hold, and then the rest begins by itself
        XCTAssertTrue(app.buttons["skip"].waitForExistence(timeout: 25), app.debugDescription)
        app.buttons["skip"].tap()
        XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["finish"].tap()
        XCTAssertTrue(app.buttons["stopHold"].waitForExistence(timeout: 5), app.debugDescription)
        Thread.sleep(forTimeInterval: 6.5)
        app.buttons["stopHold"].tap()
        XCTAssertTrue(app.buttons["skip"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["skip"].tap()
    }

    /// Two warm-up sets, then the first real one. And a superset: straight on, a rest, and taken apart.
    func testWarmAndPair() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["TEEP_SCREEN"] = "warm"
        app.launch()
        XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(app.buttons["weight"].label.contains("30"), app.debugDescription)
        app.buttons["finish"].tap()
        XCTAssertTrue(app.buttons["skip"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["skip"].tap()
        XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["weight"].label.contains("45"), app.debugDescription)
        app.buttons["menu"].firstMatch.tap()
        XCTAssertTrue(app.buttons["skipWarm"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["skipWarm"].tap()
        XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["weight"].label.contains("60"), app.debugDescription)
        app.terminate()
        app.launchEnvironment["TEEP_SCREEN"] = "super1"
        app.launch()
        XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 30), app.debugDescription)
        app.buttons["finish"].tap()
        XCTAssertTrue(shows(app, "חתירה בכבל בישיבה"), app.debugDescription)
        XCTAssertFalse(app.buttons["skip"].exists, app.debugDescription)
        app.buttons["finish"].tap()
        XCTAssertTrue(app.buttons["skip"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["skip"].tap()
        XCTAssertTrue(shows(app, "לחיצת חזה במכונה"), app.debugDescription)
        app.buttons["exercise"].tap()
        XCTAssertTrue(app.buttons["split"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["split"].tap()
        XCTAssertTrue(app.buttons["finish"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["finish"].tap()
        XCTAssertTrue(app.buttons["skip"].waitForExistence(timeout: 10), app.debugDescription)
    }

    func testNewExercise() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["TEEP_SCREEN"] = "set"
        app.launch()
        XCTAssertTrue(app.buttons["exercise"].waitForExistence(timeout: 30), app.debugDescription)
        app.buttons["exercise"].tap()
        XCTAssertTrue(app.buttons["go0"].waitForExistence(timeout: 10), app.debugDescription)
        find(app, "newExercise").tap()
        XCTAssertTrue(app.buttons["otherName"].waitForExistence(timeout: 10), app.debugDescription)
        find(app, "group0").tap()
        XCTAssertTrue(app.buttons["item1"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["item1"].tap()
        XCTAssertTrue(shows(app, "שכיבות סמיכה"), app.debugDescription)
        app.buttons["finish"].tap()
        XCTAssertTrue(app.buttons["skip"].waitForExistence(timeout: 10), app.debugDescription)
    }

    /// Turns the page until the button is there.
    private func find(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        for _ in 0..<6 where !(app.buttons[id].exists && app.buttons[id].isHittable) { app.swipeUp() }
        XCTAssertTrue(app.buttons[id].exists, app.debugDescription)
        return app.buttons[id]
    }

    /// The name in the line carries marks of direction that cannot be seen, so only its end is compared.
    private func sets(_ app: XCUIApplication, _ n: Int) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "identifier == 'setsNow' AND label ENDSWITH %@", "· \(n) סטים")).firstMatch.waitForExistence(timeout: 5)
    }

    func testWholeRun() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["TEEP_SCREEN"] = "runflow"
        app.launch()
        XCTAssertTrue(app.buttons["begin"].waitForExistence(timeout: 30))
        app.buttons["begin"].tap()
        // the warm up of five seconds ends by itself, the work by a press, the cool down by itself again
        XCTAssertTrue(app.staticTexts["עבודה \u{2066}1/1\u{2069}"].waitForExistence(timeout: 20), app.debugDescription)
        app.buttons["nextStep"].tap()
        XCTAssertTrue(app.staticTexts["done"].waitForExistence(timeout: 20), app.debugDescription)
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["כבר בוצע היום"].waitForExistence(timeout: 5))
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
        app.launchEnvironment["TEEP_SAMPLE"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["begin"].waitForExistence(timeout: 30))
        // Now and then a simulator loses a touch. It is pressed again, and the count is written down, so that it is never hidden.
        var taps = 0
        while app.buttons["begin"].exists, taps < 4 {
            taps += 1
            app.buttons["begin"].tap()
            _ = app.buttons["begin"].waitForNonExistence(timeout: 5)
        }
        XCTAssertFalse(app.buttons["begin"].exists, "the workout did not start after \(taps) presses")
        let pulse = app.descendants(matching: .any)["pulse"].firstMatch
        var step = 0
        func look() {
            step += 1
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "step\(step)"
            shot.lifetime = .keepAlways
            add(shot)
        }
        func arrived(_ seconds: Double) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if pulse.exists, pulse.label.rangeOfCharacter(from: .decimalDigits) != nil { return true }
                sleep(1)
            }
            return false
        }
        // Apple's permission window belongs to the watch's own process (Carousel), so its buttons are looked for there:
        // review, then for writing and again for reading: allow everything, scroll down and go on.
        let system = XCUIApplication(bundleIdentifier: "com.apple.Carousel")
        let review = system.buttons["UIA.Health.WatchAuthSheet.ReviewButton"].firstMatch // by its id: the word changes with the language
        // "Next" after writing, "Done" after reading: a cell of the list, not a button.
        let goOn = system.cells["UIA.Health.WatchAuthSheet.ConfigureCell.Button"].firstMatch
        let all = system.cells["UIA.Health.WatchAuthSheet.SwitchCellALL_REQUESTED_DATA"].firstMatch
        let allSwitch = all.switches.firstMatch
        // On a second run the permission is already there.
        let asked = review.waitForExistence(timeout: 20)
        look()
        if asked { review.tap() }
        sleep(1)
        look()
        for _ in 1...14 where asked {
            if allSwitch.exists, allSwitch.isHittable, (allSwitch.value as? String) == "0" {
                allSwitch.tap()
            } else if goOn.exists, goOn.isHittable {
                goOn.tap()
            } else if system.collectionViews.firstMatch.exists {
                system.collectionViews.firstMatch.swipeUp()
            } else {
                break
            }
            sleep(1)
            look()
        }
        let start = Date()
        let came = arrived(90)
        look()
        let trace = pulse.exists ? "label=\(pulse.label), trace: \(pulse.value ?? "")" : "no pulse line on the screen"
        let note = XCTAttachment(string: "PULSE asked=\(asked) taps=\(taps) came=\(came) after \(Int(Date().timeIntervalSince(start))) s, \(trace)")
        note.name = "note"
        note.lifetime = .keepAlways
        add(note)
        if came { return }
        XCTFail("no pulse. \(trace) On the screen: " + app.debugDescription + "\nSystem: " + system.debugDescription)
    }
}
