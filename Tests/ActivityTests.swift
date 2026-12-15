import HealthKit
import XCTest

@testable import HealthView

final class ActivityTests: XCTestCase {
  var cal: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/London")!
    calendar.firstWeekday = 2
    return calendar
  }
  func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d))!
  }
  func testOverlappingSourcesUseOneMergedSumPerMetric() {
    // This checks our query contract. HealthKit's device arbitration needs a real Watch and iPhone.
    let range = Selection(date(2026, 3, 29)).interval(cal)
    for type in [Health.steps, Health.distance] {
      let query = Health.dailyQuery(type, range: range)
      XCTAssertEqual(query.options, .cumulativeSum)
      XCTAssertFalse(query.options.contains(.separateBySource))
      XCTAssertEqual(query.anchorDate, range.start)
      XCTAssertEqual(query.intervalComponents.day, 1)
    }
  }

  func testHourlyQueriesUseMergedCumulativeBuckets() {
    let range = Selection(date(2026, 3, 29)).interval(cal)
    for type in [Health.steps, Health.distance] {
      let query = Health.hourlyQuery(type, range: range)
      XCTAssertEqual(query.options, .cumulativeSum)
      XCTAssertFalse(query.options.contains(.separateBySource))
      XCTAssertEqual(query.anchorDate, range.start)
      XCTAssertEqual(query.intervalComponents.hour, 1)
    }
  }

  func testHourIntervalsFollowDaylightSavingTransitionsAndCurrentTime() {
    let spring = Selection(date(2026, 3, 29))
    let autumn = Selection(date(2026, 10, 25))
    XCTAssertEqual(spring.hourIntervals(calendar: cal, through: date(2026, 3, 30)).count, 23)
    XCTAssertEqual(autumn.hourIntervals(calendar: cal, through: date(2026, 10, 26)).count, 25)

    let partial = spring.hourIntervals(
      calendar: cal, through: cal.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 5))!)
    XCTAssertEqual(partial.count, 4)
    XCTAssertEqual(partial.first?.start, spring.interval(cal).start)
  }

  func testDaysFollowLocalMidnight() {
    XCTAssertEqual(Selection(date(2026, 3, 29)).interval(cal).duration, 23 * 3600)
    XCTAssertEqual(Selection(date(2026, 10, 25)).interval(cal).duration, 25 * 3600)
    XCTAssertEqual(
      Selection(date(2026, 1, 1), scale: .week).interval(cal).start, date(2025, 12, 29))
  }
  func testPreserveDay() {
    var s = Selection(date(2026, 1, 31), scale: .month)
    for expected in [date(2026, 2, 28), date(2026, 3, 31), date(2026, 4, 30)] {
      s.move(1, calendar: cal, now: date(2030, 1, 1))
      XCTAssertEqual(s.date, expected)
    }
    s.scale = .day
    s.move(-1, calendar: cal, now: date(2030, 1, 1))
    s.scale = .month
    s.move(1, calendar: cal, now: date(2030, 1, 1))
    XCTAssertEqual(s.date, date(2026, 5, 29))
  }
  func testLeapYearAndFutureLimit() {
    var s = Selection(date(2024, 2, 29), scale: .year)
    for _ in 0..<5 { s.move(1, calendar: cal, now: date(2028, 12, 1)) }
    XCTAssertEqual(s.date, date(2028, 2, 29))
  }
  func testDetailRowsJumpToAppropriateScale() {
    let row = date(2026, 7, 14)
    XCTAssertEqual(
      Selection(date(2026, 7, 10), scale: .week).detailSelection(for: row),
      Selection(row, scale: .day))
    XCTAssertEqual(
      Selection(date(2026, 7, 1), scale: .month).detailSelection(for: row),
      Selection(row, scale: .day))
    XCTAssertEqual(
      Selection(date(2026, 7, 1), scale: .year).detailSelection(for: row),
      Selection(row, scale: .month))
  }
  func testMissingAndZero() {
    let samples = [Totals(), Totals(steps: 0), Totals(steps: 4, metres: 21)]
    XCTAssertEqual(Totals.combine(samples, average: true), Totals(steps: 2, metres: 21))
    XCTAssertEqual(Totals.combine([Totals()]), Totals())
    XCTAssertTrue(Totals(steps: 0, metres: 0).complete)
    XCTAssertEqual(
      Totals(metres: 1609.344).distance(true),
      Totals(metres: 1000).distance(false).replacingOccurrences(of: "km", with: "mi"))
  }
  func testYearUsesDailyValues() {
    let report = Report(
      days: [
        Day(id: date(2024, 1, 1), totals: Totals(steps: 1)),
        Day(id: date(2024, 1, 2), totals: Totals(steps: 2)),
        Day(id: date(2024, 2, 1), totals: Totals(steps: 6)),
      ], miles: false, refreshed: Date())
    XCTAssertEqual(report.rows(.year, calendar: cal).map { $0.totals.steps }, [3, 6])
    XCTAssertEqual(report.average.steps, 3)
  }
  func testStepRanksTopThreePeriodsAndExcludesMissingValues() {
    let report = Report(
      days: [
        Day(id: date(2026, 12, 2), totals: Totals(steps: 12542)),
        Day(id: date(2026, 12, 3), totals: Totals(steps: 8950)),
        Day(id: date(2026, 12, 4), totals: Totals(steps: 12455)),
        Day(id: date(2026, 12, 5), totals: Totals(steps: 16915)),
        Day(id: date(2026, 12, 7), totals: Totals(steps: 17208)),
        Day(id: date(2026, 12, 9), totals: Totals(steps: 20066)),
        Day(id: date(2026, 12, 10), totals: Totals()),
      ], miles: false, refreshed: Date())
    let ranks = report.stepRanks(.month, calendar: cal)
    XCTAssertEqual(ranks[date(2026, 12, 9)], 1)
    XCTAssertEqual(ranks[date(2026, 12, 7)], 2)
    XCTAssertEqual(ranks[date(2026, 12, 5)], 3)
    XCTAssertNil(ranks[date(2026, 12, 10)])
  }
  func testWidgetOrderingAndRollover() {
    let period = Selection(date(2026, 3, 29)).interval(cal)
    func reading(_ time: Double, _ steps: Double?, _ metres: Double?) -> Reading {
      Reading(
        period: period, started: period.start + time, refreshed: period.start + time + 1,
        totals: Totals(steps: steps, metres: metres), miles: false)
    }
    let partial = reading(1, 12, nil)
    let pair = reading(2, 13, 9)
    let later = reading(3, nil, 10)
    let correction = reading(4, 10, 6)
    XCTAssertEqual(Reading.choose(nil, partial, today: period), partial)
    XCTAssertEqual(Reading.choose(partial, pair, today: period), pair)
    XCTAssertEqual(Reading.choose(pair, later, today: period), pair)
    XCTAssertEqual(Reading.choose(pair, nil, today: period), pair)
    XCTAssertEqual(Reading.choose(pair, correction, today: period), correction)
    XCTAssertEqual(Reading.choose(correction, pair, today: period), correction)
    XCTAssertNil(Reading.choose(pair, later, today: Selection(period.end).interval(cal)))
    var utc = cal
    utc.timeZone = .gmt
    XCTAssertNil(Reading.choose(pair, nil, today: Selection(period.start).interval(utc)))
  }
}
