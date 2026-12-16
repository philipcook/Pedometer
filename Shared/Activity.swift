import Foundation

enum Scale: String, CaseIterable {
  case day = "Day"
  case week = "Week"
  case month = "Month"
  case year = "Year"

  var localizedTitle: String {
    switch self {
    case .day: String(localized: "Day")
    case .week: String(localized: "Week")
    case .month: String(localized: "Month")
    case .year: String(localized: "Year")
    }
  }

  var component: Calendar.Component {
    switch self {
    case .day: .day
    case .week: .weekOfYear
    case .month: .month
    case .year: .year
    }
  }
}

struct Selection: Hashable {
  var date: Date
  var scale: Scale = .day
  private var preferredDay: Int?
  init(_ date: Date, scale: Scale = .day) {
    self.date = date
    self.scale = scale
  }

  func interval(_ calendar: Calendar) -> DateInterval {
    calendar.dateInterval(of: scale.component, for: date)!
  }

  func hourIntervals(calendar: Calendar, through end: Date) -> [DateInterval] {
    let period = interval(calendar)
    let limit = min(period.end, end)
    guard let firstHour = calendar.dateInterval(of: .hour, for: period.start) else { return [] }
    var hour = firstHour
    var intervals = [DateInterval]()
    while hour.start < limit {
      intervals.append(hour)
      guard let next = calendar.dateInterval(of: .hour, for: hour.end) else { break }
      hour = next
    }
    return intervals
  }

  mutating func move(_ delta: Int, calendar: Calendar, now: Date) {
    guard let next = calendar.date(byAdding: scale.component, value: delta, to: date),
      next < calendar.dateInterval(of: scale.component, for: now)!.end
    else { return }
    var target = next
    if scale == .month || scale == .year {
      let preferred = preferredDay ?? calendar.component(.day, from: date)
      preferredDay = preferred
      let last = calendar.range(of: .day, in: .month, for: next)!.count
      let offset = min(preferred, last) - calendar.component(.day, from: next)
      target = calendar.date(byAdding: .day, value: offset, to: next)!
    } else {
      preferredDay = nil
    }
    date = min(target, now)
  }

  func title(_ calendar: Calendar) -> String {
    switch scale {
    case .day: return date.formatted(.dateTime.weekday(.wide).day().month().year())
    case .week:
      let range = interval(calendar)
      return range.start.formatted(.dateTime.day().month().year()) + " – "
        + range.end.addingTimeInterval(-1).formatted(.dateTime.day().month().year())
    case .month: return date.formatted(.dateTime.month(.wide).year())
    case .year: return date.formatted(.dateTime.year())
    }
  }

  func detailSelection(for rowDate: Date) -> Selection {
    Selection(rowDate, scale: scale == .year ? .month : .day)
  }
}

struct Totals: Codable, Hashable {
  var steps: Double?
  var metres: Double?
  var complete: Bool { steps != nil && metres != nil }
  var empty: Bool { steps == nil && metres == nil }

  // Provisional: average each metric over days with readings, including measured zero.
  static func combine(_ values: [Totals], average: Bool = false) -> Totals {
    func reduce(_ key: KeyPath<Totals, Double?>) -> Double? {
      let samples = values.compactMap { $0[keyPath: key] }
      guard !samples.isEmpty else { return nil }
      return samples.reduce(0, +) / (average ? Double(samples.count) : 1)
    }
    return Totals(steps: reduce(\.steps), metres: reduce(\.metres))
  }

  var stepText: String { steps?.rounded().formatted(.number.precision(.fractionLength(0))) ?? "—" }
  func distance(_ miles: Bool) -> String {
    guard let metres else { return "—" }
    let value = metres / (miles ? 1609.344 : 1000)
    let number = value.formatted(.number.precision(.fractionLength(2)))
    let unit = miles ? UnitLength.miles.symbol : UnitLength.kilometers.symbol
    return "\(number) \(unit)"
  }
}

struct Day: Identifiable, Hashable {
  let id: Date
  let totals: Totals
}

struct Hour: Identifiable {
  let id: Date
  let totals: Totals
}

struct Report {
  let days: [Day]
  var hours: [Hour] = []
  let miles: Bool
  let refreshed: Date
  var totals: Totals { Totals.combine(days.map(\.totals)) }
  var average: Totals { Totals.combine(days.map(\.totals), average: true) }

  func rows(_ scale: Scale, calendar: Calendar) -> [Day] {
    guard scale == .year else { return days }
    let months = Dictionary(grouping: days) { calendar.dateInterval(of: .month, for: $0.id)!.start }
    return months.keys.sorted().map {
      Day(id: $0, totals: Totals.combine(months[$0]!.map(\.totals)))
    }
  }

  func stepRanks(_ scale: Scale, calendar: Calendar) -> [Date: Int] {
    Self.topSteps(rows(scale, calendar: calendar).map { ($0.id, $0.totals) })
  }

  var hourStepRanks: [Date: Int] { Self.topSteps(hours.map { ($0.id, $0.totals) }) }

  private static func topSteps(_ rows: [(Date, Totals)]) -> [Date: Int] {
    let ranked = rows
      .compactMap { id, totals -> (Date, Double)? in
        guard let steps = totals.steps else { return nil }
        return (id, steps)
      }
      .sorted {
        if $0.1 != $1.1 { return $0.1 > $1.1 }
        return $0.0 < $1.0
      }
    return Dictionary(uniqueKeysWithValues: ranked.prefix(3).enumerated().map {
      ($0.element.0, $0.offset + 1)
    })
  }
}

struct Reading: Codable, Equatable {
  let period: DateInterval
  let started: Date
  let refreshed: Date
  let totals: Totals
  let miles: Bool

  static func choose(_ old: Reading?, _ incoming: Reading?, today: DateInterval) -> Reading? {
    let saved = old?.period == today ? old : nil
    guard let incoming, incoming.period == today, !incoming.totals.empty else { return saved }
    if let saved,
      saved.started > incoming.started || (saved.totals.complete && !incoming.totals.complete)
    {
      return saved
    }
    return incoming
  }
}
