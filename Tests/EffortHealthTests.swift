import HealthKit
import XCTest
@testable import HealthView

final class EffortHealthTests: XCTestCase {
  func testVisibleScoreTypes() {
    let end = Date()
    let start = end.addingTimeInterval(-600)
    let manual = HKQuantitySample(
      type: HKQuantityType(.workoutEffortScore),
      quantity: HKQuantity(unit: .appleEffortScore(), doubleValue: 7), start: start, end: end)
    let estimated = HKQuantitySample(
      type: HKQuantityType(.estimatedWorkoutEffortScore),
      quantity: HKQuantity(unit: .appleEffortScore(), doubleValue: 5), start: start, end: end)
    XCTAssertEqual(WorkoutEffortHealth.visibleScoreIDs(in: [manual]), [manual.uuid])
    XCTAssertEqual(WorkoutEffortHealth.visibleScoreIDs(in: [estimated]), [estimated.uuid])
  }

  func testRelationshipScope() async {
    let first = UUID()
    let second = UUID()
    let segment = UUID()
    let estimate = UUID()
    let failure = UUID()
    // Return unrelated relationships too, as can happen in a batch.
    let reader = WorkoutEffortHealth { id in
      if id == failure { throw CocoaError(.fileReadNoPermission) }
      return [
        EffortRelationship(workoutID: first, isSegment: false, hasScore: true),
        EffortRelationship(workoutID: second, isSegment: false, hasScore: false),
        EffortRelationship(workoutID: segment, isSegment: true, hasScore: true),
        EffortRelationship(workoutID: estimate, isSegment: false, hasScore: true),
      ]
    }
    var states: [EffortState] = []
    for id in [first, second, segment, estimate, failure] {
      states.append(await reader.state(for: id))
    }
    XCTAssertEqual(states, [.rated, .noVisibleScore, .partial, .rated, .unavailable])
  }
}

#if DEBUG

extension EffortHealthTests {
  func testWriteGuard() async throws {
    for guardCase in [0, 11, 3, 4, 5] {
      let fixture = EffortWriteFixture()
      let writer = fixture.writer(
        allowed: guardCase != 4, state: guardCase == 3 ? .rated : .noVisibleScore,
        exists: guardCase != 5)
      do {
        try await writer.save(score: guardCase, workoutID: fixture.workout.uuid)
        XCTFail("Invalid write should fail")
      } catch {}
      let writes = await fixture.writes
      XCTAssertEqual(writes, 0)
    }
  }

  func testInterruptedLink() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appending(path: "Pending.json")
    let fixture = EffortWriteFixture(failFirstLink: true)
    let writer = fixture.writer(file: file)
    do {
      try await writer.save(score: 7, workoutID: fixture.workout.uuid)
      XCTFail("Interrupted link should be reported")
    } catch {}
    let reopened = fixture.writer(file: file)
    try await reopened.save(score: 7, workoutID: fixture.workout.uuid)
    let verified = try await fixture.writer(file: file).savedAssociation(for: fixture.workout.uuid)
    XCTAssertEqual(verified, true)
    let writes = await fixture.writes
    XCTAssertEqual(writes, 1)
  }

  func testConcurrentSave() async {
    let fixture = EffortWriteFixture()
    let writer = fixture.writer()
    async let first: Void? = try? writer.save(score: 7, workoutID: fixture.workout.uuid)
    async let second: Void? = try? writer.save(score: 7, workoutID: fixture.workout.uuid)
    _ = await (first, second)
    let writes = await fixture.writes
    XCTAssertEqual(writes, 1)
  }
}

private actor EffortWriteFixture {
  nonisolated let workout: HKWorkout
  private(set) var writes = 0
  private var sample: HKQuantitySample?
  private var links: Set<UUID> = []
  private var failFirstLink: Bool

  init(failFirstLink: Bool = false) {
    workout = HKWorkout(
      activityType: .walking, start: Date().addingTimeInterval(-600), end: Date())
    self.failFirstLink = failFirstLink
  }

  nonisolated func writer(
    allowed: Bool = true, state: EffortState = .noVisibleScore, exists: Bool = true,
    file: URL? = nil
  ) -> EffortWriter {
    EffortWriter(file: file, store: .init(
      authorized: { allowed },
      workout: { id in exists && self.workout.uuid == id ? self.workout : nil },
      inspect: { _ in
        let links = await self.links
        return EffortInspection(state: links.isEmpty ? state : .rated, sampleIDs: links)
      },
      sample: { id in
        let sample = await self.sample
        return sample?.uuid == id ? sample : nil
      },
      save: { sample in await self.save(sample) },
      link: { sample, _ in try await self.link(sample) }))
  }

  func save(_ sample: HKQuantitySample) {
    writes += 1
    self.sample = sample
  }

  func link(_ sample: HKQuantitySample) throws {
    if failFirstLink {
      failFirstLink = false
      throw CocoaError(.fileWriteUnknown)
    }
    links.insert(sample.uuid)
  }
}
#endif
