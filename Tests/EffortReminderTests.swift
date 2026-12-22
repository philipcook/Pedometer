import XCTest
@testable import HealthView

final class EffortReminderTests: XCTestCase {
  func testSchedule() throws {
    let now = Date()
    let baseline = candidate(now)
    let added = candidate(now.addingTimeInterval(1))
    for resolution in [.rated, .dismissed, .deleted, .disabled] as [Resolution] {
      var ledger = EffortReminderLedger()
      let initial = [baseline]
      XCTAssertTrue(ledger.update(initial, now: now, delay: 900, pending: []).schedule.isEmpty)
      let nextTime = now.addingTimeInterval(2)
      let next = ledger.update(initial + [added], now: nextTime, delay: 900, pending: [])
      let request = try XCTUnwrap(next.schedule.first)
      XCTAssertEqual(next.schedule.count, 1)
      XCTAssertEqual(request.fireDate, nextTime.addingTimeInterval(900))
      let pending: Set = [request.id]
      XCTAssertTrue(ledger.update(
        initial + [added], now: nextTime, delay: 900, pending: pending
      ).schedule.isEmpty)
      let latest: [EffortReminderCandidate]?
      switch resolution {
      case .rated, .dismissed:
        latest = initial + [EffortReminderCandidate(id: added.id, end: added.end, eligible: false)]
      case .deleted: latest = initial
      case .disabled: latest = nil
      }
      let resolved = latest.map {
        ledger.update($0, now: nextTime, delay: 900, pending: pending)
      } ?? ledger.disable(pending: pending)
      XCTAssertEqual(resolved.cancel, pending)
      XCTAssertTrue(resolved.schedule.isEmpty)
    }
  }

  func testDeliveredRequestIsNotRescheduled() throws {
    let now = Date()
    let baseline = candidate(now)
    let added = candidate(now)
    var ledger = EffortReminderLedger()
    _ = ledger.update([baseline], now: now, delay: 900, pending: [])
    let scheduled = try XCTUnwrap(ledger.update(
      [baseline, added], now: now, delay: 900, pending: []
    ).schedule.first)
    XCTAssertTrue(ledger.update(
      [baseline, added], now: scheduled.fireDate, delay: 900, pending: []
    ).schedule.isEmpty)
  }

  func testLocked() throws {
    let now = Date()
    let baseline = candidate(now)
    let added = candidate(now.addingTimeInterval(1))
    var ledger = EffortReminderLedger()
    _ = ledger.update([baseline], now: now, delay: 900, pending: [])
    XCTAssertTrue(ledger.unavailable(pending: []).schedule.isEmpty)
    XCTAssertEqual(ledger.update(
      [baseline, added], now: now.addingTimeInterval(10), delay: 900, pending: []
    ).schedule.count, 1)
  }

  func testLateTap() throws {
    let now = Date()
    let first = candidate(now)
    let next = candidate(now)
    var ledger = EffortReminderLedger()
    _ = ledger.update([first], now: now, delay: 900, pending: [])
    let scheduled = try XCTUnwrap(ledger.update(
      [first, next], now: now, delay: 900, pending: []
    ).schedule.first)
    XCTAssertEqual(ledger.destination(request: scheduled.id, fresh: [next]), next.id)
    XCTAssertNil(ledger.destination(request: scheduled.id, fresh: [first]))
  }

  private enum Resolution { case rated, dismissed, deleted, disabled }

  private func candidate(_ end: Date) -> EffortReminderCandidate {
    EffortReminderCandidate(id: UUID(), end: end, eligible: true)
  }
}
