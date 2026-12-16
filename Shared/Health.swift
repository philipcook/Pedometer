import HealthKit

enum Health {
  static let store = HKHealthStore()
  static let steps = HKQuantityType(.stepCount)
  static let distance = HKQuantityType(.distanceWalkingRunning)
  static var types: Set<HKObjectType> { [steps, distance] }

  static func dailyQuery(_ type: HKQuantityType, range: DateInterval)
    -> HKStatisticsCollectionQueryDescriptor
  {
    statisticsQuery(type, range: range, component: .day)
  }

  static func hourlyQuery(_ type: HKQuantityType, range: DateInterval)
    -> HKStatisticsCollectionQueryDescriptor
  {
    statisticsQuery(type, range: range, component: .hour)
  }

  private static func statisticsQuery(
    _ type: HKQuantityType, range: DateInterval, component: Calendar.Component
  ) -> HKStatisticsCollectionQueryDescriptor {
    let filter = HKQuery.predicateForSamples(withStart: range.start, end: range.end)
    let intervalComponents =
      component == .hour ? DateComponents(hour: 1) : DateComponents(day: 1)
    // HealthKit merges sources. Summing per-device results would count overlapping activity twice.
    return HKStatisticsCollectionQueryDescriptor(
      predicate: .quantitySample(type: type, predicate: filter),
      options: .cumulativeSum, anchorDate: range.start,
      intervalComponents: intervalComponents)
  }

  static func buckets(
    _ type: HKQuantityType, range: DateInterval, component: Calendar.Component = .day
  ) async -> HKStatisticsCollection? {
    let query =
      component == .hour
      ? hourlyQuery(type, range: range)
      : dailyQuery(type, range: range)
    return try? await query.result(for: store)
  }

  static func hourly(_ selection: Selection, calendar: Calendar, now: Date = Date()) async -> [Hour]
  {
    let period = selection.interval(calendar)
    let range = DateInterval(
      start: period.start, end: max(period.start, min(now, period.end)))
    let intervals = selection.hourIntervals(calendar: calendar, through: now)
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-synthetic") {
        return intervals.enumerated().map { index, interval in
          let emptyFixture = ProcessInfo.processInfo.arguments.contains("-synthetic-empty-hours")
          let totals: Totals =
            emptyFixture && index % 3 != 2
            ? (index % 2 == 0 ? Totals() : Totals(steps: 0, metres: 0))
            : Totals(
              steps: 250 + Double(index * 31 % 240),
              metres: 180 + Double(index * 23 % 190))
          return Hour(
            id: interval.start,
            totals: totals)
        }
      }
    #endif
    async let counts = buckets(steps, range: range, component: .hour)
    async let lengths = buckets(distance, range: range, component: .hour)
    let (c, d) = await (counts, lengths)
    return intervals.map { interval in
      Hour(
        id: interval.start,
        totals: Totals(
          steps: c?.statistics(for: interval.start)?.sumQuantity()?.doubleValue(for: .count()),
          metres: d?.statistics(for: interval.start)?.sumQuantity()?.doubleValue(for: .meter())))
    }
  }

  static func report(
    _ selection: Selection, calendar: Calendar, includeHourly: Bool = true
  ) async -> Report {
    let start = Date()
    let period = selection.interval(calendar)
    let range = DateInterval(start: period.start, end: max(period.start, min(start, period.end)))
    var dates = [Date]()
    var day = period.start
    while day < period.end && day <= start {
      dates.append(day)
      day = calendar.date(byAdding: .day, value: 1, to: day)!
    }
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-synthetic") {
        let rows = dates.enumerated().map { index, date in
          Day(
            id: date,
            totals: Totals(
              steps: 8432 + Double(index % 7) * 72, metres: 6240 + Double(index % 5) * 50))
        }
        let hours: [Hour]
        if includeHourly && selection.scale == .day {
          hours = await hourly(selection, calendar: calendar, now: start)
        } else {
          hours = []
        }
        return Report(days: rows, hours: hours, miles: false, refreshed: start)
      }
    #endif
    async let counts = buckets(steps, range: range)
    async let lengths = buckets(distance, range: range)
    let preferred = try? await store.preferredUnits(for: [distance])
    let miles =
      preferred?[distance].map { $0 == HKUnit.mile() }
      ?? (Locale.current.measurementSystem == .us || Locale.current.measurementSystem == .uk)
    let (c, d) = await (counts, lengths)
    let rows = dates.map { date in
      Day(
        id: date,
        totals: Totals(
          steps: c?.statistics(for: date)?.sumQuantity()?.doubleValue(for: .count()),
          metres: d?.statistics(for: date)?.sumQuantity()?.doubleValue(for: .meter())))
    }
    let hours: [Hour]
    if includeHourly && selection.scale == .day {
      hours = await hourly(selection, calendar: calendar, now: start)
    } else {
      hours = []
    }
    return Report(days: rows, hours: hours, miles: miles, refreshed: Date())
  }

  static func today() async -> Reading? {
    let now = Date()
    let selection = Selection(now)
    let calendar = Calendar.current
    guard HKHealthStore.isHealthDataAvailable() else { return Store.update() }
    let report = await report(selection, calendar: calendar, includeHourly: false)
    let reading = Reading(
      period: selection.interval(calendar), started: now, refreshed: report.refreshed,
      totals: report.totals, miles: report.miles)
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-synthetic") { return reading }
    #endif
    return Store.update(reading)
  }
}
