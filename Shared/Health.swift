import HealthKit

enum Health {
  static let store = HKHealthStore()
  static let steps = HKQuantityType(.stepCount)
  static let distance = HKQuantityType(.distanceWalkingRunning)
  static var types: Set<HKObjectType> { [steps, distance] }

  static func dailyQuery(_ type: HKQuantityType, range: DateInterval)
    -> HKStatisticsCollectionQueryDescriptor
  {
    let filter = HKQuery.predicateForSamples(withStart: range.start, end: range.end)
    // HealthKit merges sources. Summing per-device results would count overlapping activity twice.
    return HKStatisticsCollectionQueryDescriptor(
      predicate: .quantitySample(type: type, predicate: filter),
      options: .cumulativeSum, anchorDate: range.start, intervalComponents: DateComponents(day: 1))
  }

  static func buckets(_ type: HKQuantityType, range: DateInterval) async -> HKStatisticsCollection?
  {
    return try? await dailyQuery(type, range: range).result(for: store)
  }

  static func report(_ selection: Selection, calendar: Calendar) async -> Report {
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
        return Report(days: rows, miles: false, refreshed: start)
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
    return Report(days: rows, miles: miles, refreshed: Date())
  }

  static func today() async -> Reading? {
    let now = Date()
    let selection = Selection(now)
    let calendar = Calendar.current
    guard HKHealthStore.isHealthDataAvailable() else { return Store.update() }
    let report = await report(selection, calendar: calendar)
    let reading = Reading(
      period: selection.interval(calendar), started: now, refreshed: report.refreshed,
      totals: report.totals, miles: report.miles)
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-synthetic") { return reading }
    #endif
    return Store.update(reading)
  }
}
