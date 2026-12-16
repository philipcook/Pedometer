import XCTest

@testable import HealthView

final class DetailSortTests: XCTestCase {
  func testSortingByDateAndStepsWithTiesAndMissingValues() {
    let rows = [
      Day(id: Date(timeIntervalSince1970: 4), totals: Totals()),
      Day(id: Date(timeIntervalSince1970: 3), totals: Totals(steps: 10)),
      Day(id: Date(timeIntervalSince1970: 1), totals: Totals(steps: 0)),
      Day(id: Date(timeIntervalSince1970: 2), totals: Totals(steps: 10)),
      Day(id: Date(timeIntervalSince1970: 5), totals: Totals()),
    ]
    XCTAssertEqual(
      DetailSort.chronological.sorted(rows, date: \.id, totals: \.totals).map(\.id),
      [rows[2], rows[3], rows[1], rows[0], rows[4]].map(\.id))
    XCTAssertEqual(
      DetailSort.steps.sorted(rows, date: \.id, totals: \.totals).map(\.id),
      [rows[3], rows[1], rows[2], rows[0], rows[4]].map(\.id))
    let hours = rows.map { Hour(id: $0.id, totals: $0.totals) }
    XCTAssertEqual(
      DetailSort.steps.sorted(hours, date: \.id, totals: \.totals).map(\.id),
      [rows[3], rows[1], rows[2], rows[0], rows[4]].map(\.id))
  }
}
