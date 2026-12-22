import HealthKit

enum EffortState: Equatable, Sendable {
  case rated, noVisibleScore, partial, unavailable
}

struct EffortRelationship: Sendable {
  let workoutID: UUID
  let isSegment: Bool
  let hasScore: Bool
}

struct WorkoutEffortHealth: Sendable {
  let relationships: @Sendable (UUID) async throws -> [EffortRelationship]

  private static let scoreTypes: Set<HKSampleType> = [
    HKQuantityType(.workoutEffortScore), HKQuantityType(.estimatedWorkoutEffortScore),
  ]

  static let live = WorkoutEffortHealth { workoutID in
    let result = try await queryRelationships(workoutID)
    return result.map { relationship in
      EffortRelationship(
        workoutID: relationship.workout.uuid, isSegment: relationship.activity != nil,
        hasScore: !visibleScoreIDs(in: relationship.samples ?? []).isEmpty)
    }
  }

  static func visibleScoreIDs(in samples: [HKSample]) -> Set<UUID> {
    Set(samples.lazy.filter { scoreTypes.contains($0.sampleType) }.map(\.uuid))
  }

  private static func queryRelationships(_ workoutID: UUID) async throws
    -> [HKWorkoutEffortRelationship]
  {
    let descriptor = HKWorkoutEffortRelationshipQueryDescriptor(
      predicate: HKQuery.predicateForObject(with: workoutID), anchor: nil, option: .default)
    // The one-shot descriptor owns the query lifetime.
    return try await descriptor.result(for: Health.store).relationships
  }

  #if DEBUG
    static func inspect(_ workoutID: UUID) async throws -> EffortInspection {
      let relationships = try await queryRelationships(workoutID).filter {
        $0.workout.uuid == workoutID
      }
      let samples = visibleScoreIDs(in: relationships.filter { $0.activity == nil }
        .flatMap { $0.samples ?? [] })
      let segment = relationships.contains {
        $0.activity != nil && !visibleScoreIDs(in: $0.samples ?? []).isEmpty
      }
      return EffortInspection(
        state: samples.isEmpty ? (segment ? .partial : .noVisibleScore) : .rated,
        sampleIDs: samples)
    }
  #endif

  static func seesExternalRating(for workoutID: UUID) async -> Bool {
    guard let bundle = Bundle.main.bundleIdentifier,
      let relationships = try? await queryRelationships(workoutID)
    else { return false }
    return relationships.contains { relationship in
      relationship.workout.uuid == workoutID && relationship.activity == nil
        && relationship.samples?.contains {
          scoreTypes.contains($0.sampleType) && $0.sourceRevision.source.bundleIdentifier != bundle
        } == true
    }
  }

  static var workoutReadTypes: Set<HKSampleType> {
    scoreTypes.union([HKWorkoutType.workoutType()])
  }

  static func requestReadAccess() async throws {
    try await Health.store.requestAuthorization(toShare: [], read: Set<HKObjectType>(workoutReadTypes))
  }

  static func workouts(from start: Date, through end: Date) async throws -> [HKWorkout] {
    let predicate = HKQuery.predicateForSamples(
      withStart: start, end: end, options: [.strictEndDate])
    return try await HKSampleQueryDescriptor(
      predicates: [.workout(predicate)], sortDescriptors: []
    ).result(for: Health.store)
  }

  func state(for workout: HKWorkout) async -> EffortState {
    await state(for: workout.uuid)
  }

  func state(for workoutID: UUID) async -> EffortState {
    do {
      let scores = try await relationships(workoutID).filter {
        $0.workoutID == workoutID && $0.hasScore
      }
      if scores.contains(where: { !$0.isSegment }) { return .rated }
      return scores.isEmpty ? .noVisibleScore : .partial
    } catch {
      return .unavailable
    }
  }
}

extension WorkoutEffortHealth {
  static func recent(from start: Date, through end: Date) async throws -> [EffortRow] {
    let workouts = try await workouts(from: start, through: end)
    var rows: [EffortRow] = []
    for workout in workouts {
      try Task.checkCancellation()
      let source = workout.sourceRevision.source
      rows.append(EffortRow(
        id: workout.uuid, sourceID: source.bundleIdentifier, sourceName: source.name,
        activity: workout.workoutActivityType.rawValue,
        activityName: workout.workoutActivityType.effortDisplayName,
        start: workout.startDate, end: workout.endDate, duration: workout.duration,
        state: await live.state(for: workout)))
    }
    return rows
  }
}
