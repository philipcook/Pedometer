import XCTest

@testable import HealthView

final class ActivityIntentTests: XCTestCase {
  func testStepsAreIndependentOfDistance() throws {
    let totals = Totals(steps: 123.6)
    XCTAssertEqual(try totals.shortcutSteps(), 124)
    XCTAssertThrowsError(try totals.shortcutDistance(miles: false))
  }

  func testDistanceCarriesSelectedUnitWithoutLosingPrecision() throws {
    let totals = Totals(metres: 1609.344)
    XCTAssertThrowsError(try totals.shortcutSteps())
    let miles = try totals.shortcutDistance(miles: true)
    XCTAssertEqual(miles.unit, .miles)
    XCTAssertEqual(miles.value, 1, accuracy: 0.000001)
    let km = try totals.shortcutDistance(miles: false)
    XCTAssertEqual(km.unit, .kilometers)
    XCTAssertEqual(km.value, 1.609344, accuracy: 0.000001)
  }

  func testMeasuredZeroIsAvailable() throws {
    let totals = Totals(steps: 0, metres: 0)
    XCTAssertEqual(try totals.shortcutSteps(), 0)
    XCTAssertEqual(try totals.shortcutDistance(miles: false).value, 0)
  }
}
