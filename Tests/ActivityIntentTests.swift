import AppIntents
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

  func testLockedActionsRequireTodaysRequestedMetric() throws {
    let now = Date()
    let today = Selection(now).interval(.current)
    let saved = Reading(
      period: today, started: now, refreshed: now, totals: Totals(steps: 0), miles: false)
    XCTAssertEqual(try lockedReading(saved, for: \.steps, today: today), saved)
    XCTAssertThrowsError(try lockedReading(nil, for: \.steps, today: today))
    XCTAssertThrowsError(try lockedReading(saved, for: \.metres, today: today))
    let tomorrow = Selection(today.end).interval(.current)
    XCTAssertThrowsError(try lockedReading(saved, for: \.steps, today: tomorrow))
  }

  func testLastRefreshUsesSavedCompletionTimeForTodayOnly() throws {
    let today = Selection(Date()).interval(.current)
    let refreshed = today.start.addingTimeInterval(60)
    let saved = Reading(
      period: today, started: today.start, refreshed: refreshed, totals: Totals(metres: 0),
      miles: false)
    XCTAssertEqual(try GetLastRefreshTimeIntent.refreshTime(saved, today: today), refreshed)
    XCTAssertThrowsError(try GetLastRefreshTimeIntent.refreshTime(nil, today: today))
    let tomorrow = Selection(today.end).interval(.current)
    XCTAssertThrowsError(try GetLastRefreshTimeIntent.refreshTime(saved, today: tomorrow))
  }

  func testRefreshRequiresLocalUnlockAndSavesMeasuredZero() throws {
    XCTAssertEqual(RefreshActivityIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
    let today = Selection(Date()).interval(.current)
    let live = Reading(
      period: today, started: today.start, refreshed: today.start.addingTimeInterval(30),
      totals: Totals(steps: 0, metres: 0), miles: false)
    XCTAssertEqual(try RefreshActivityIntent.save(live) { $0 }, live.refreshed)
    XCTAssertThrowsError(try RefreshActivityIntent.save(live) { _ in nil })
    let old = Reading(
      period: today, started: today.start.addingTimeInterval(-1), refreshed: today.start,
      totals: live.totals, miles: false)
    XCTAssertThrowsError(try RefreshActivityIntent.save(live) { _ in old })
  }

  func testIncompleteRefreshLeavesSnapshotAlone() {
    let now = Date()
    for totals in [Totals(), Totals(steps: 1), Totals(metres: 1)] {
      let live = Reading(
        period: Selection(now).interval(.current), started: now, refreshed: now,
        totals: totals, miles: false)
      XCTAssertThrowsError(try RefreshActivityIntent.save(live) { _ in
        XCTFail("An incomplete refresh should not write to the shared store")
        return nil
      })
    }
  }
}
