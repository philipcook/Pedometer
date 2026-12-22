import HealthKit
import Observation

struct EffortRow: Identifiable, Equatable, Sendable {
  let id: UUID
  let sourceID: String
  let sourceName: String
  let activity: UInt
  let activityName: String
  let start: Date
  let end: Date
  let duration: TimeInterval
  let state: EffortState
}

@MainActor @Observable final class EffortReview {
  static let shared = makeShared()

  private var preferences: EffortPreferences
  private var rows: [EffortRow] = []
  private var generation = 0
  var presented = false

  private let read: @Sendable (Date, Date) async throws -> [EffortRow]

  init(
    preferences: EffortPreferences,
    read: @escaping @Sendable (Date, Date) async throws -> [EffortRow]
  ) {
    self.preferences = preferences
    self.read = read
  }

  var settings: EffortPreferences.Settings { preferences.settings }
  var available: [EffortRow] { rows.filter { settings.dismissed[$0.id] == nil } }
  var visible: [EffortRow] {
    available.filter {
      (settings.source == nil || settings.source == $0.sourceID)
        && (settings.activity == nil || settings.activity == $0.activity)
    }
  }
  var dismissed: [EffortRow] { rows.filter { settings.dismissed[$0.id] != nil } }

  func loadPreferences() throws { try preferences.load() }
  func enable() throws { try preferences.update { $0.enabled = true } }

  func disable() throws {
    try preferences.update { $0 = .init() }
    clear()
  }

  func clear() {
    generation += 1
    rows = []
  }

  func filter(source: String?, activity: UInt?) throws {
    try preferences.update {
      $0.source = source
      $0.activity = activity
    }
  }

  func dismiss(_ row: EffortRow) throws {
    try preferences.update { $0.dismissed[row.id] = row.end }
  }

  func restore(_ id: UUID) throws {
    try preferences.update { $0.dismissed.removeValue(forKey: id) }
  }

  nonisolated static func startOfWindow(now: Date, calendar: Calendar) -> Date {
    let today = calendar.startOfDay(for: now)
    return calendar.date(byAdding: .day, value: -6, to: today) ?? today
  }

  @discardableResult func refresh(now: Date, calendar: Calendar) async throws -> [EffortRow] {
    generation += 1
    let revision = generation
    guard settings.enabled else { return [] }
    let start = Self.startOfWindow(now: now, calendar: calendar)
    do {
      let result = try await read(start, now)
      try Task.checkCancellation()
      guard revision == generation else { throw CancellationError() }
      try preferences.update { $0.dismissed = $0.dismissed.filter { $0.value >= start } }
      rows = result.filter { $0.end >= start && $0.end <= now }.sorted {
        if $0.end != $1.end { return $0.end > $1.end }
        return $0.id.uuidString < $1.id.uuidString
      }
      return visible
    } catch {
      if revision == generation { rows = [] }
      throw error
    }
  }

  private static func makeShared() -> EffortReview {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-synthetic") {
        return EffortReview(preferences: EffortPreferences(file: nil)) { _, end in
          let finished = Calendar.current.startOfDay(for: end).addingTimeInterval(-3600)
          return [
            EffortRow(
              id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1)),
              sourceID: "synthetic", sourceName: "Sample Workouts", activity: 52,
              activityName: "Walking", start: finished.addingTimeInterval(-1800),
              end: finished, duration: 1800, state: .noVisibleScore),
          ]
        }
      }
    #endif
    return EffortReview(preferences: .init(file: EffortStorage.file("Review.json"))) { start, end in
      try await WorkoutEffortHealth.recent(from: start, through: end)
    }
  }
}
