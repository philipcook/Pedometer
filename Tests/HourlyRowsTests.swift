import XCTest

@testable import HealthView

final class HourlyRowsTests: XCTestCase {
  func testHideEmptyHoursWithoutHidingEitherMetric() {
    let totals = [
      Totals(), Totals(steps: 0, metres: 0), Totals(steps: 5),
      Totals(steps: 0), Totals(metres: 2), Totals(metres: 0), Totals(),
    ]
    let hours = totals.enumerated().map {
      Hour(id: Date(timeIntervalSince1970: Double($0.offset) * 3600), totals: $0.element)
    }
    XCTAssertEqual(HourlyRows.visible(hours, hideEmpty: true).map(\.id), [hours[2].id, hours[4].id])
    XCTAssertEqual(HourlyRows.visible(hours, hideEmpty: false).map(\.id), hours.map(\.id))
    XCTAssertTrue(HourlyRows.visible([], hideEmpty: true).isEmpty)
  }
}
