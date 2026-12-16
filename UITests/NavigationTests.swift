import XCTest

final class NavigationTests: XCTestCase {
  @MainActor func testActivitySummarySettingPersists() {
    let app = XCUIApplication()
    app.launchArguments = ["-synthetic", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
    app.launch()
    let summary = app.descendants(matching: .any).matching(identifier: "activitySummary").firstMatch
    XCTAssertTrue(summary.waitForExistence(timeout: 10))
    app.buttons["Settings"].tap()
    app.buttons["Show Activity Summary"].tap()
    XCTAssertFalse(summary.exists)
    app.terminate()
    app.launch()
    XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 10))
    XCTAssertFalse(summary.exists)
    app.buttons["Settings"].tap()
    app.buttons["Show Activity Summary"].tap()
    XCTAssertTrue(summary.waitForExistence(timeout: 10))
  }

  @MainActor func testSummaryAndCompactMetricsAppearBeforeDetails() {
    let app = XCUIApplication()
    app.launchArguments = ["-synthetic", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
    app.launch()
    let steps = app.descendants(matching: .any).matching(identifier: "stepsMetric").firstMatch
    let distance = app.buttons["distanceMetric"]
    let summary = app.descendants(matching: .any).matching(identifier: "activitySummary").firstMatch
    let row = app.descendants(matching: .any).matching(identifier: "hourlyDetailRow").firstMatch
    XCTAssertTrue(steps.waitForExistence(timeout: 10))
    XCTAssertTrue(distance.exists)
    XCTAssertTrue(summary.exists)
    XCTAssertTrue(row.waitForExistence(timeout: 10))
    XCTAssertLessThan(steps.frame.maxX, distance.frame.maxX)
    XCTAssertEqual(steps.frame.minY, distance.frame.minY, accuracy: 2)
    XCTAssertGreaterThan(summary.frame.minY, steps.frame.minY)
    XCTAssertGreaterThan(row.frame.minY, summary.frame.minY)
  }

  @MainActor func testBrowse() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-synthetic", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
    app.launch()
    XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 10))
    let hourlyRows = app.descendants(matching: .any).matching(identifier: "hourlyDetailRow")
    XCTAssertTrue(hourlyRows.firstMatch.waitForExistence(timeout: 10))
    let next = app.buttons["Next period"]
    XCTAssertFalse(next.isEnabled)
    for scale in ["Day", "Week", "Month", "Year"] {
      let title = app.staticTexts["periodTitle"]
      let previousTitle = title.label
      app.segmentedControls.buttons[scale].tap()
      if scale != "Day" {
        let changed = expectation(
          for: NSPredicate(format: "label != %@", previousTitle), evaluatedWith: title)
        wait(for: [changed], timeout: 10)
      }
      let original = title.label
      app.buttons["Previous period"].tap()
      XCTAssertNotEqual(title.label, original)
      XCTAssertTrue(next.isEnabled)
      next.tap()
      XCTAssertEqual(title.label, original)
    }
    app.segmentedControls.buttons["Day"].tap()
    XCTAssertTrue(app.staticTexts["Today"].exists)
    app.swipeRight()
    XCTAssertTrue(next.isEnabled)
    app.swipeLeft()
    XCTAssertFalse(next.isEnabled)
  }

  @MainActor func testDetailSorting() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-synthetic", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
    app.launch()
    app.segmentedControls.buttons["Week"].tap()
    app.buttons["Previous period"].tap()
    let rows = app.buttons.matching(identifier: "detailRow")
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
    let first = rows.element(boundBy: 0).label
    app.swipeUp()
    let last = rows.element(boundBy: 6).label
    app.swipeDown()

    app.buttons["Sort details"].tap()
    app.buttons["Steps: highest first"].tap()
    XCTAssertEqual(rows.element(boundBy: 0).label, last)
    app.buttons["Sort details"].tap()
    app.buttons["Chronological"].tap()
    XCTAssertEqual(rows.element(boundBy: 0).label, first)
    XCTAssertFalse(app.buttons["Today"].exists)
  }

  @MainActor func testDetailRowJump() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-synthetic", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
    app.launch()
    XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 10))

    app.segmentedControls.buttons["Month"].tap()
    let monthTitle = app.staticTexts["periodTitle"].label
    let monthRow = app.buttons.matching(identifier: "detailRow").firstMatch
    XCTAssertTrue(monthRow.waitForExistence(timeout: 10))
    monthRow.tap()
    XCTAssertTrue(app.segmentedControls.buttons["Day"].isSelected)
    XCTAssertNotEqual(app.staticTexts["periodTitle"].label, monthTitle)

    app.segmentedControls.buttons["Year"].tap()
    let yearRow = app.buttons.matching(identifier: "detailRow").firstMatch
    XCTAssertTrue(yearRow.waitForExistence(timeout: 10))
    yearRow.tap()
    XCTAssertTrue(app.segmentedControls.buttons["Month"].isSelected)
  }

  @MainActor func testHideEmptyHoursSetting() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-synthetic", "-synthetic-empty-hours", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
    ]
    app.launch()
    XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 10))
    app.buttons["Previous period"].tap()
    let emptyRow = app.descendants(matching: .any).matching(identifier: "emptyHourlyDetailRow").firstMatch
    XCTAssertTrue(emptyRow.waitForExistence(timeout: 10))
    emptyRow.tap()
    XCTAssertTrue(emptyRow.exists)
    app.buttons["Settings"].tap()
    app.buttons["Hide Empty Hours"].tap()
    XCTAssertFalse(emptyRow.exists)
    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "hourlyDetailRow").firstMatch.exists)
    app.terminate()
    app.launch()
    XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 10))
    app.buttons["Previous period"].tap()
    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "hourlyDetailRow").firstMatch.waitForExistence(timeout: 10))
    XCTAssertFalse(emptyRow.exists)
    app.buttons["Settings"].tap()
    app.buttons["Hide Empty Hours"].tap()
    XCTAssertTrue(emptyRow.waitForExistence(timeout: 5))
  }

  @MainActor func testSimulatedHistoryUnlock() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-synthetic", "-purchase-poc", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
    ]
    app.launch()
    XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 10))
    app.segmentedControls.buttons["Week"].tap()
    XCTAssertTrue(app.segmentedControls.buttons["Week"].isSelected)

    app.segmentedControls.buttons["Month"].tap()
    XCTAssertTrue(app.buttons["simulateUnlock"].waitForExistence(timeout: 5))
    app.buttons["Not now"].tap()
    XCTAssertTrue(app.segmentedControls.buttons["Week"].isSelected)

    app.buttons["Previous period"].tap()
    XCTAssertTrue(app.buttons["simulateUnlock"].waitForExistence(timeout: 5))
    app.buttons["Not now"].tap()

    app.segmentedControls.buttons["Year"].tap()
    XCTAssertTrue(app.buttons["simulateUnlock"].waitForExistence(timeout: 5))
    app.buttons["simulateUnlock"].tap()
    XCTAssertTrue(app.segmentedControls.buttons["Year"].isSelected)
    app.segmentedControls.buttons["Month"].tap()
    XCTAssertTrue(app.segmentedControls.buttons["Month"].isSelected)
    app.buttons["Previous period"].tap()
    XCTAssertFalse(app.buttons["simulateUnlock"].exists)
  }
}
