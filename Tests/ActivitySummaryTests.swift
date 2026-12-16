import XCTest

@testable import HealthView

final class ActivitySummaryTests: XCTestCase {
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    calendar.firstWeekday = 2
    return calendar
  }

  private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day))!
  }

  private func request(
    _ selection: Selection, days: [Day], allowPrevious: Bool = true
  ) -> ActivitySummaryRequest {
    ActivitySummaryRequest(
      selection: selection, days: days, calendar: calendar,
      locale: Locale(identifier: "en_GB"), allowPrevious: allowPrevious)
  }

  func testDayComparisonUsesActualPreviousReading() {
    let today = date(2026, 4, 2)
    let yesterday = date(2026, 4, 1)
    let current = request(
      Selection(today), days: [Day(id: today, totals: Totals(steps: 12500, metres: 1000))])
    let previous = Report(
      days: [Day(id: yesterday, totals: Totals(steps: 2500))],
      miles: false, refreshed: today)
    let input = ActivitySummaryInput(request: current, previous: previous)
    XCTAssertTrue(input.hasData)
    XCTAssertTrue(input.prompt.contains("10,000 more steps"))
    XCTAssertFalse(input.prompt.contains("missing"))
    XCTAssertFalse(input.prompt.contains("incomplete"))

    let missing = Report(days: [Day(id: yesterday, totals: Totals())], miles: false, refreshed: today)
    XCTAssertFalse(ActivitySummaryInput(request: current, previous: missing).prompt.contains("more steps"))
  }

  func testDayPromptUsesWeekdaysWithoutFullDatesOrActivityTypes() {
    let selected = date(2026, 12, 15)
    let previousDay = date(2026, 12, 14)
    let current = request(
      Selection(selected),
      days: [Day(id: selected, totals: Totals(steps: 1000, metres: 2000))])
    let previous = Report(
      days: [Day(id: previousDay, totals: Totals(steps: 500, metres: 1000))],
      miles: false, refreshed: selected)
    let prompt = ActivitySummaryInput(request: current, previous: previous).prompt
    XCTAssertTrue(prompt.contains("Tuesday"))
    XCTAssertTrue(prompt.contains("Monday"))
    XCTAssertTrue(prompt.contains("more distance"))
    XCTAssertFalse(prompt.contains("December"))
    XCTAssertFalse(prompt.contains("2026"))
    XCTAssertFalse(prompt.localizedCaseInsensitiveContains("walking"))
    XCTAssertFalse(prompt.localizedCaseInsensitiveContains("running"))
  }

  func testWeekPromptUsesWeekdayAndPeriodDescriptionsWithoutFullDates() {
    let selected = date(2026, 12, 15)
    let currentStart = date(2026, 12, 14)
    let previousStart = date(2026, 12, 7)
    func days(from start: Date, extra: Double) -> [Day] {
      (0..<7).map {
        Day(id: calendar.date(byAdding: .day, value: $0, to: start)!,
          totals: Totals(steps: 1000 + ($0 == 0 ? extra : 0)))
      }
    }
    let current = request(
      Selection(selected, scale: .week), days: days(from: currentStart, extra: 100))
    let previous = Report(days: days(from: previousStart, extra: 0), miles: false, refreshed: selected)
    let prompt = ActivitySummaryInput(request: current, previous: previous).prompt
    XCTAssertTrue(prompt.contains("Monday"))
    XCTAssertTrue(prompt.contains("the selected week"))
    XCTAssertTrue(prompt.contains("the previous week"))
    XCTAssertFalse(prompt.contains("December"))
    XCTAssertFalse(prompt.contains("2026"))
  }

  func testMonthlyComparisonRequiresCompleteReadings() {
    let april = (1...30).map { Day(id: date(2026, 4, $0), totals: Totals(steps: 100)) }
    let may = (1...31).map { Day(id: date(2026, 5, $0), totals: Totals(steps: 200)) }
    let full = request(Selection(date(2026, 5, 1), scale: .year), days: april + may)
    let input = ActivitySummaryInput(request: full, previous: nil)
    XCTAssertTrue(input.prompt.contains("3,200 more steps"))

    var incomplete = may
    incomplete[3] = Day(id: incomplete[3].id, totals: Totals())
    let partial = request(Selection(date(2026, 5, 1), scale: .year), days: april + incomplete)
    XCTAssertFalse(ActivitySummaryInput(request: partial, previous: nil).prompt.contains("more steps"))
  }

  func testMostActiveDayAndMeasuredZero() {
    let days = [
      Day(id: date(2026, 4, 1), totals: Totals(steps: 0)),
      Day(id: date(2026, 4, 2), totals: Totals(steps: 200)),
    ]
    let input = ActivitySummaryInput(
      request: request(Selection(date(2026, 4, 1), scale: .month), days: days), previous: nil)
    XCTAssertTrue(input.prompt.contains("highest recorded steps"))
    XCTAssertTrue(input.prompt.contains("200 steps"))
    XCTAssertFalse(ActivitySummaryInput(
      request: request(Selection(date(2026, 4, 1)), days: [Day(id: days[0].id, totals: Totals())]),
      previous: nil).hasData)
  }

  func testUnavailableNewDayDoesNotInvalidateAnUnchangedSummary() {
    let first = Day(id: date(2026, 4, 1), totals: Totals(steps: 200))
    let empty = Day(id: date(2026, 4, 2), totals: Totals())
    let selection = Selection(first.id, scale: .month)
    let old = ActivitySummaryInput(request: request(selection, days: [first]), previous: nil)
    let new = ActivitySummaryInput(request: request(selection, days: [first, empty]), previous: nil)
    XCTAssertEqual(old.cacheKey, new.cacheKey)
  }

  func testComparisonChangesInvalidateCacheButRefreshTimesDoNot() {
    let today = date(2026, 4, 2)
    let yesterday = date(2026, 4, 1)
    let current = request(
      Selection(today), days: [Day(id: today, totals: Totals(steps: 500))])
    func previous(_ steps: Double, refreshed: Date) -> Report {
      Report(days: [Day(id: yesterday, totals: Totals(steps: steps))],
        miles: false, refreshed: refreshed)
    }
    let first = ActivitySummaryInput(request: current, previous: previous(200, refreshed: today))
    let same = ActivitySummaryInput(
      request: current, previous: previous(200, refreshed: today.addingTimeInterval(60)))
    let changed = ActivitySummaryInput(request: current, previous: previous(300, refreshed: today))
    XCTAssertEqual(first.cacheKey, same.cacheKey)
    XCTAssertNotEqual(first.cacheKey, changed.cacheKey)
  }

  func testCacheSurvivesServiceRecreationAndInvalidatesOnNewData() async throws {
    actor Counter {
      var value = 0
      func next() -> String { value += 1; return "Summary \(value)" }
    }
    let counter = Counter()
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let generator: (String) async throws -> String = { _ in await counter.next() }
    let service = ActivitySummaryService(file: file, generate: generator)
    let day = date(2026, 4, 1)
    let first = request(Selection(day), days: [Day(id: day, totals: Totals(steps: 42))])
    let input = ActivitySummaryInput(request: first, previous: nil)
    let firstResult = try await service.summary(for: input)
    let cachedResult = try await service.summary(for: input)
    XCTAssertEqual(firstResult, "Summary 1")
    XCTAssertEqual(cachedResult, "Summary 1")
    let restored = ActivitySummaryService(file: file, generate: generator)
    let restoredResult = try await restored.summary(for: input)
    XCTAssertEqual(restoredResult, "Summary 1")

    let changed = request(Selection(day), days: [Day(id: day, totals: Totals(steps: 42.1))])
    let updated = try await restored.summary(
      for: ActivitySummaryInput(request: changed, previous: nil))
    XCTAssertEqual(updated, "Summary 2")
  }

  func testBackgroundGenerationIsSharedAndSurvivesViewCancellation() async throws {
    actor Counter {
      var value = 0
      func next() async throws -> String {
        value += 1
        try await Task.sleep(for: .milliseconds(100))
        return "A friendly summary."
      }
    }
    let counter = Counter()
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let service = ActivitySummaryService(file: file, generate: { _ in try await counter.next() })
    let day = date(2026, 4, 1)
    let request = request(
      Selection(day), days: [Day(id: day, totals: Totals(steps: 42))], allowPrevious: false)
    let first = await service.start(request)
    let second = await service.start(request)
    let view = Task { try await first.value }
    view.cancel()
    let result = try await second.value
    let firstCount = await counter.value
    XCTAssertEqual(result, "A friendly summary.")
    XCTAssertEqual(firstCount, 1)
    let cached = await service.start(request)
    let cachedResult = try await cached.value
    let secondCount = await counter.value
    XCTAssertEqual(cachedResult, "A friendly summary.")
    XCTAssertEqual(secondCount, 1)
  }

  func testDisablingCancelsBackgroundGeneration() async throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let service = ActivitySummaryService(file: file, generate: { _ in
      try await Task.sleep(for: .seconds(30))
      return "Unexpected"
    })
    let day = date(2026, 4, 1)
    let input = request(
      Selection(day), days: [Day(id: day, totals: Totals(steps: 42))], allowPrevious: false)
    let task = await service.start(input)
    await service.cancelAll()
    do {
      _ = try await task.value
      XCTFail("Cancelled generation should not succeed")
    } catch is CancellationError {
      XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
  }

  func testOutputIsOneParagraphAndLimitedToSixtyWords() {
    let text = Array(repeating: "word", count: 61).joined(separator: "\n")
    let result = ActivitySummaryService.paragraph(text)
    XCTAssertEqual(result.split(separator: " ").count, 60)
    XCTAssertFalse(result.contains("\n"))
    XCTAssertTrue(result.hasSuffix("…"))
  }
}
