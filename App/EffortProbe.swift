#if DEBUG
import HealthKit
import SwiftUI

struct EffortInspection: Sendable {
  let state: EffortState
  let sampleIDs: Set<UUID>
}

actor EffortWriter {
  struct Store: Sendable {
    let authorized: @Sendable () -> Bool
    let workout: @Sendable (UUID) async throws -> HKWorkout?
    let inspect: @Sendable (UUID) async throws -> EffortInspection
    let sample: @Sendable (UUID) async throws -> HKQuantitySample?
    let save: @Sendable (HKQuantitySample) async throws -> Void
    let link: @Sendable (HKQuantitySample, HKWorkout) async throws -> Void
  }

  private struct Pending: Codable {
    let sampleID: UUID
    let end: Date
  }

  enum SaveError: LocalizedError {
    case invalidScore, busy, denied, changed, uncertain

    var errorDescription: String? {
      switch self {
      case .invalidScore: String(localized: "Choose an effort from 1 to 10.")
      case .busy: String(localized: "This workout is already being saved.")
      case .denied: String(localized: "Allow Footnotes to write Workout Effort in Health.")
      case .changed: String(localized: "The workout changed. Check Fitness and refresh.")
      case .uncertain: String(localized: "Couldn’t verify effort. Check Fitness before trying again.")
      }
    }
  }

  static let live = EffortWriter(file: EffortStorage.file("ProbeWrites.json"), store: .init(
    authorized: { Health.store.authorizationStatus(for: scoreType) == .sharingAuthorized },
    workout: { id in
      try await HKSampleQueryDescriptor(
        predicates: [.workout(HKQuery.predicateForObject(with: id))], sortDescriptors: [], limit: 1
      ).result(for: Health.store).first
    },
    inspect: { id in try await WorkoutEffortHealth.inspect(id) },
    sample: { id in
      try await HKSampleQueryDescriptor(
        predicates: [.quantitySample(type: scoreType, predicate: HKQuery.predicateForObject(with: id))],
        sortDescriptors: [], limit: 1
      ).result(for: Health.store).first
    },
    save: { sample in try await Health.store.save(sample) },
    link: { sample, workout in
      try await Health.store.relateWorkoutEffortSample(sample, with: workout, activity: nil)
    }))

  private static let scoreType = HKQuantityType(.workoutEffortScore)
  private let file: URL?
  private let store: Store
  private var pending: [UUID: Pending]?
  private var inFlight: Set<UUID> = []

  init(file: URL?, store: Store) {
    self.file = file
    self.store = store
  }

  static func requestSharing() async throws {
    try await Health.store.requestAuthorization(toShare: [scoreType], read: [])
  }

  func save(score: Int, workoutID: UUID) async throws {
    guard (1...10).contains(score) else { throw SaveError.invalidScore }
    guard inFlight.insert(workoutID).inserted else { throw SaveError.busy }
    defer { inFlight.remove(workoutID) }
    guard store.authorized() else { throw SaveError.denied }
    let now = Date()
    let start = EffortReview.startOfWindow(now: now, calendar: .current)
    guard let workout = try await store.workout(workoutID),
      workout.endDate >= start, workout.endDate <= now
    else { throw SaveError.changed }

    try loadJournal()
    let existing = pending?[workoutID]
    let sample: HKQuantitySample
    if let existing {
      guard let saved = try await store.sample(existing.sampleID),
        saved.quantity.doubleValue(for: .appleEffortScore()) == Double(score)
      else { throw SaveError.uncertain }
      sample = saved
    } else {
      sample = HKQuantitySample(
        type: Self.scoreType,
        quantity: HKQuantity(unit: .appleEffortScore(), doubleValue: Double(score)),
        start: workout.startDate, end: workout.endDate)
    }
    let check = try await store.inspect(workoutID)
    if existing != nil && check.sampleIDs.contains(sample.uuid) { return }
    guard check.state == .noVisibleScore else { throw SaveError.changed }
    guard store.authorized() else { throw SaveError.denied }
    try Task.checkCancellation()

    do {
      if existing == nil {
        var journal = (pending ?? [:]).filter { $0.value.end >= start }
        journal[workoutID] = Pending(sampleID: sample.uuid, end: workout.endDate)
        if let file { try EffortStorage.write(journal, to: file) }
        pending = journal
        try await store.save(sample)
      }
      try await store.link(sample, workout)
      guard try await store.inspect(workoutID).sampleIDs.contains(sample.uuid) else {
        throw SaveError.uncertain
      }
    } catch {
      throw SaveError.uncertain
    }
  }

  func savedAssociation(for workoutID: UUID) async throws -> Bool? {
    try loadJournal()
    guard let recorded = pending?[workoutID] else { return nil }
    return try await store.inspect(workoutID).sampleIDs.contains(recorded.sampleID)
  }

  private func loadJournal() throws {
    guard pending == nil else { return }
    guard let file else {
      pending = [:]
      return
    }
    do {
      pending = try JSONDecoder().decode([UUID: Pending].self, from: Data(contentsOf: file))
    } catch CocoaError.fileReadNoSuchFile {
      pending = [:]
    }
  }
}

struct EffortProbe: View {
  let workoutID: UUID
  let didSave: () async -> Void
  @State private var score: Int?
  @State private var confirmedUnrated = false
  @State private var saving = false
  @State private var message: String?

  var body: some View {
    Section("Debug Write Experiment") {
      Toggle("I compared one known rated session and confirmed this workout is unrated in Fitness", isOn: $confirmedUnrated)
      Picker("Effort", selection: $score) {
        Text("Select Effort").tag(nil as Int?)
        ForEach(1...10, id: \.self) { score in
          Text("\(score) · \(description(score))").tag(Optional(score))
        }
      }
      Button("Save") {
        guard let score, confirmedUnrated else { return }
        saving = true
        Task {
          defer { saving = false }
          do {
            try await EffortWriter.requestSharing()
            try await EffortWriter.live.save(score: score, workoutID: workoutID)
            await didSave()
          } catch let error as EffortWriter.SaveError {
            message = error.errorDescription
          } catch {
            message = EffortWriter.SaveError.uncertain.errorDescription
          }
        }
      }
      .disabled(score == nil || !confirmedUnrated || saving)
      if saving { ProgressView("Saving Effort…") }
      if let message { Text(message).foregroundStyle(.secondary) }
    }
    .interactiveDismissDisabled(saving)
  }

  private func description(_ score: Int) -> String {
    switch score {
    case 1...3: String(localized: "Easy")
    case 4...6: String(localized: "Moderate")
    case 7...8: String(localized: "Hard")
    default: String(localized: "All Out")
    }
  }
}
struct EffortProbeAssociation: View {
  let workoutID: UUID
  @State private var status: LocalizedStringKey = "Checking the saved association…"

  var body: some View {
    Text(status)
      .foregroundStyle(.secondary)
      .task(id: workoutID) {
        do {
          switch try await EffortWriter.live.savedAssociation(for: workoutID) {
          case true?: status = "Saved sample association verified."
          case false?: status = "Saved sample association could not be verified."
          case nil: status = "This probe has no save record for this workout."
          }
        } catch {
          status = "Saved sample association could not be checked."
        }
      }
  }
}
#endif
