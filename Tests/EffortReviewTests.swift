import XCTest
@testable import HealthView

@MainActor
final class EffortReviewTests: XCTestCase {
  func testWindow() async throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
    let parser = ISO8601DateFormatter()
    for (today, midnight) in [
      ("2026-03-12T19:00:00Z", "2026-03-06T08:00:00Z"),
      ("2026-11-05T20:00:00Z", "2026-10-30T07:00:00Z"),
    ] {
      let now = try XCTUnwrap(parser.date(from: today))
      let start = try XCTUnwrap(parser.date(from: midnight))
      let boundary = row(end: start)
      let rows = [row(end: start.addingTimeInterval(-1)), boundary, row(end: now.addingTimeInterval(1))]
      let review = EffortReview(preferences: EffortPreferences(file: nil)) { _, _ in rows }
      try review.enable()
      let result = try await review.refresh(now: now, calendar: calendar)
      XCTAssertEqual(result, [boundary])
    }
  }

  func testFilters() async throws {
    let now = Date()
    let first = row(end: now)
    let second = row(end: now)
    let differentSource = row(end: now, source: "synthetic.other")
    let differentType = row(end: now, activity: 37)
    let review = EffortReview(preferences: EffortPreferences(file: nil)) { _, _ in
      [first, second, differentSource, differentType]
    }
    try review.enable()
    _ = try await review.refresh(now: now, calendar: .current)
    try review.filter(source: first.sourceID, activity: first.activity)
    try review.dismiss(first)
    XCTAssertEqual(review.visible, [second])
    XCTAssertEqual(review.dismissed, [first])
    try review.restore(first.id)
    XCTAssertEqual(review.visible.map(\.id), [first.id, second.id].sorted {
      $0.uuidString < $1.uuidString
    })
  }

  func testPreferencesRoundTripAndClear() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appending(path: "Review.json")
    let id = UUID()
    let date = Date()
    var original = EffortPreferences(file: file)
    try original.load()
    XCTAssertFalse(original.settings.enabled)
    try original.update {
      $0.enabled = true
      $0.source = "synthetic"
      $0.activity = 52
      $0.dismissed[id] = date
    }
    var reopened = EffortPreferences(file: file)
    try reopened.load()
    XCTAssertEqual(reopened.settings, original.settings)
    try reopened.update { $0 = .init() }
    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
  }

  func testLateRefresh() async throws {
    let now = Date()
    let old = row(end: now.addingTimeInterval(-1))
    let latest = row(end: now)
    let gate = RefreshGate()
    let review = EffortReview(preferences: EffortPreferences(file: nil)) { _, end in
      if end < now {
        await gate.pause()
        return [old]
      }
      return [latest]
    }
    try review.enable()
    let earlier = Task { try await review.refresh(now: old.end, calendar: .current) }
    await gate.waitUntilPaused()
    _ = try await review.refresh(now: now, calendar: .current)
    await gate.resume()
    do {
      _ = try await earlier.value
      XCTFail("Superseded refresh must throw")
    } catch is CancellationError {}
    XCTAssertEqual(review.visible, [latest])
  }

  private func row(end: Date, source: String = "synthetic.one", activity: UInt = 52) -> EffortRow {
    EffortRow(
      id: UUID(), sourceID: source, sourceName: "Synthetic", activity: activity,
      activityName: "Walking", start: end.addingTimeInterval(-600), end: end,
      duration: 600, state: .noVisibleScore)
  }
}

private actor RefreshGate {
  private var paused: CheckedContinuation<Void, Never>?
  private var waiter: CheckedContinuation<Void, Never>?

  func pause() async {
    await withCheckedContinuation { continuation in
      paused = continuation
      waiter?.resume()
      waiter = nil
    }
  }

  func waitUntilPaused() async {
    guard paused == nil else { return }
    await withCheckedContinuation { waiter = $0 }
  }

  func resume() {
    paused?.resume()
    paused = nil
  }
}
