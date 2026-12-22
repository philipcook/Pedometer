import XCTest

final class EffortReviewUITests: XCTestCase {
  @MainActor func testFallback() {
    continueAfterFailure = false
    let app = openReview()
    app.descendants(matching: .any)["effortWorkout"].tap()
    XCTAssertTrue(app.staticTexts["In Fitness, open Sessions and find this workout by date and start time. Review or add effort there, then return to Footnotes."].exists)
    XCTAssertFalse(app.buttons["Save"].exists)
  }

  @MainActor func testDismiss() {
    continueAfterFailure = false
    let app = openReview()
    app.descendants(matching: .any)["effortWorkout"].swipeLeft()
    app.buttons["Dismiss"].tap()
    XCTAssertFalse(app.descendants(matching: .any)["effortWorkout"].exists)
    let dismissed = app.buttons["Dismissed Workouts"]
    if !dismissed.isHittable { app.swipeUp() }
    dismissed.tap()
    app.buttons["Restore"].tap()
    app.navigationBars["Dismissed Workouts"].buttons["Workout Effort"].tap()
    XCTAssertTrue(app.descendants(matching: .any)["effortWorkout"].exists)
  }

  @MainActor func testProbeRoute() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-synthetic", "-effort-probe", "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10))
    app.buttons["Settings"].tap()
    app.buttons["Workout Effort Probe"].tap()
    XCTAssertTrue(app.navigationBars["Workout Effort Probe"].waitForExistence(timeout: 10))
  }

  @MainActor private func openReview() -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-synthetic", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
    app.launch()
    XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10))
    app.buttons["Settings"].tap()
    app.buttons["Workout Effort"].tap()
    let toggle = app.switches["Enable Workout Review"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 10))
    XCTAssertTrue(toggle.isEnabled, app.debugDescription)
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    let enabled = NSPredicate(format: "value == %@", "1")
    expectation(for: enabled, evaluatedWith: toggle)
    waitForExpectations(timeout: 10)
    XCTAssertTrue(
      app.descendants(matching: .any)["effortWorkout"].waitForExistence(timeout: 10),
      app.debugDescription)
    return app
  }
}
