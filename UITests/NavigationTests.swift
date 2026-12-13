import XCTest

final class NavigationTests: XCTestCase {
  @MainActor func testBrowse() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-synthetic", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
    app.launch()
    XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 10))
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
}
