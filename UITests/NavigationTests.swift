import XCTest

final class NavigationTests: XCTestCase {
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
      app.segmentedControls.buttons[scale].tap()
      let title = app.staticTexts["periodTitle"]
      let original = title.label
      app.buttons["Previous period"].tap()
      XCTAssertNotEqual(title.label, original)
      XCTAssertTrue(next.isEnabled)
      next.tap()
      XCTAssertEqual(title.label, original)
    }
    app.buttons["Today"].tap()
    XCTAssertTrue(app.staticTexts["Today"].exists)
    app.swipeRight()
    XCTAssertTrue(next.isEnabled)
    app.swipeLeft()
    XCTAssertFalse(next.isEnabled)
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
}
