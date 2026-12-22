import Foundation
import HealthKit
import UIKit
import UserNotifications

struct EffortReminderCandidate: Sendable {
  let id: UUID
  let end: Date
  let eligible: Bool
}

struct EffortReminderLedger: Codable, Sendable {
  struct Request: Sendable {
    let id: UUID
    let fireDate: Date
  }

  struct Changes: Sendable {
    var schedule: [Request] = []
    var cancel: Set<UUID> = []
  }

  private struct Entry: Codable, Sendable {
    let end: Date
    let requestID: UUID
    var fireDate: Date?
  }

  private var entries: [UUID: Entry] = [:]
  private var baselined = false

  mutating func update(
    _ candidates: [EffortReminderCandidate], now: Date, delay: TimeInterval,
    pending: Set<UUID>, calendar: Calendar = .current
  ) -> Changes {
    let start = EffortReview.startOfWindow(now: now, calendar: calendar)
    entries = entries.filter { $0.value.end >= start }
    let present = Set(candidates.map(\.id))
    for id in Array(entries.keys) where !present.contains(id) {
      entries[id]?.fireDate = nil
    }

    var changes = Changes()
    var keep: Set<UUID> = []
    for candidate in candidates {
      if entries[candidate.id] == nil {
        entries[candidate.id] = Entry(
          end: candidate.end, requestID: UUID(),
          fireDate: baselined && candidate.eligible ? now.addingTimeInterval(delay) : nil)
      }
      guard candidate.eligible else {
        entries[candidate.id]?.fireDate = nil
        continue
      }
      guard let entry = entries[candidate.id], let fireDate = entry.fireDate else { continue }
      keep.insert(entry.requestID)
      if !pending.contains(entry.requestID), fireDate > now {
        changes.schedule.append(Request(id: entry.requestID, fireDate: fireDate))
      }
    }
    changes.cancel = pending.subtracting(keep)
    baselined = true
    return changes
  }

  mutating func disable(pending: Set<UUID>) -> Changes {
    self = Self()
    return unavailable(pending: pending)
  }

  func unavailable(pending: Set<UUID>) -> Changes {
    Changes(cancel: pending)
  }

  func destination(request: UUID, fresh: [EffortReminderCandidate]) -> UUID? {
    guard let id = entries.first(where: { $0.value.requestID == request })?.key else { return nil }
    return fresh.contains { $0.id == id && $0.eligible } ? id : nil
  }
}

@MainActor final class EffortReminders {
  static let shared = EffortReminders()

  // Keep delivery experimental until read visibility has been checked on iPhone.
  static var available: Bool {
    #if DEBUG && !targetEnvironment(simulator)
      true
    #else
      false
    #endif
  }

  private let center = UNUserNotificationCenter.current()
  private let file = EffortStorage.file("Reminders.json")
  private let review = EffortReview.shared
  private nonisolated static let prefix = "workout-review-"
  private var observers: [HKObserverQuery] = []
  private var running: Task<Void, Never>?
  private var reconcileAgain = false
  private var suspended = false

  private var canRead: Bool {
    !suspended && UIApplication.shared.isProtectedDataAvailable
  }

  func suspend() async {
    suspended = true
    cancel(await pendingRequests())
  }

  func resume() async {
    suspended = false
    await reconcile()
  }

  func authorize() async throws -> Bool {
    try await center.requestAuthorization(options: [.alert, .sound])
  }

  func reconcile(now: Date = Date()) async {
    if let running {
      reconcileAgain = true
      await running.value
      return
    }
    let task = Task {
      defer { running = nil }
      await synchronize(now: now)
      while reconcileAgain {
        reconcileAgain = false
        await synchronize(now: Date())
      }
    }
    running = task
    await task.value
  }

  private func synchronize(now: Date) async {
    guard canRead else {
      cancel(await pendingRequests())
      return
    }
    do {
      try review.loadPreferences()
      let preferences = review.settings
      guard Self.available, preferences.enabled,
        let delay = preferences.reminderMinutes, let known = preferences.confirmedWorkout
      else {
        cancel(await pendingRequests())
        await setObservers(false)
        do { try FileManager.default.removeItem(at: file) }
        catch CocoaError.fileNoSuchFile {}
        return
      }
      guard await center.notificationSettings().authorizationStatus == .authorized else {
        cancel(await pendingRequests())
        await setObservers(false)
        return
      }
      await setObservers(true)
      guard await WorkoutEffortHealth.seesExternalRating(for: known) else {
        cancel(await pendingRequests())
        return
      }
      let candidates = try await candidates(at: now, settings: preferences)
      let pending = await pendingRequests()
      guard canRead, review.settings == preferences else {
        cancel(pending)
        return
      }
      var ledger = try loadLedger()
      let changes = ledger.update(
        candidates, now: Date(), delay: Double(delay * 60), pending: pending)
      try EffortStorage.write(ledger, to: file)
      cancel(changes.cancel)
      for request in changes.schedule {
        guard canRead, review.settings == preferences else {
          cancel(await pendingRequests())
          return
        }
        let remaining = request.fireDate.timeIntervalSinceNow
        guard remaining > 0 else { continue }
        let content = UNMutableNotificationContent()
        content.body = String(localized: "Review workout effort in Footnotes")
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(
          timeInterval: remaining, repeats: false)
        try await center.add(UNNotificationRequest(
          identifier: Self.prefix + request.id.uuidString, content: content, trigger: trigger))
        if !canRead || review.settings != preferences {
          cancel(await pendingRequests())
          return
        }
      }
    } catch {
      cancel(await pendingRequests())
    }
  }

  nonisolated static func owns(_ identifier: String) -> Bool {
    identifier.hasPrefix(prefix)
  }

  func open(request identifier: String) async {
    guard Self.owns(identifier) else { return }
    var workout: UUID?
    if Self.available, canRead,
       let id = UUID(uuidString: String(identifier.dropFirst(Self.prefix.count))),
       let ledger = try? loadLedger(),
       (try? review.loadPreferences()) != nil {
      let settings = review.settings
      if settings.enabled, settings.reminderMinutes != nil,
         let known = settings.confirmedWorkout,
         await WorkoutEffortHealth.seesExternalRating(for: known),
         let fresh = try? await candidates(at: Date(), settings: settings),
         canRead, review.settings == settings {
        workout = ledger.destination(request: id, fresh: fresh)
      }
    }
    review.open(workout)
  }

  private func candidates(at now: Date, settings: EffortPreferences.Settings) async throws
    -> [EffortReminderCandidate]
  {
    let start = EffortReview.startOfWindow(now: now, calendar: .current)
    let rows = try await WorkoutEffortHealth.recent(from: start, through: now)
    guard !rows.contains(where: { $0.state == .unavailable }) else {
      throw CocoaError(.fileReadNoPermission)
    }
    return rows.filter { $0.end >= start && $0.end <= now }.map { row in
      EffortReminderCandidate(
        id: row.id, end: row.end, eligible: row.state == .noVisibleScore && settings.includes(row))
    }
  }

  private func loadLedger() throws -> EffortReminderLedger {
    do { return try JSONDecoder().decode(EffortReminderLedger.self, from: Data(contentsOf: file)) }
    catch CocoaError.fileReadNoSuchFile { return EffortReminderLedger() }
  }

  private func pendingRequests() async -> Set<UUID> {
    let pending = await center.pendingNotificationRequests()
    return Set(pending.compactMap {
      guard Self.owns($0.identifier) else { return nil }
      return UUID(uuidString: String($0.identifier.dropFirst(Self.prefix.count)))
    })
  }

  private func cancel(_ ids: Set<UUID>) {
    center.removePendingNotificationRequests(withIdentifiers: ids.map { Self.prefix + $0.uuidString })
  }

  private func setObservers(_ enabled: Bool) async {
    let observing = !observers.isEmpty
    guard enabled != observing else { return }
    let types = WorkoutEffortHealth.workoutReadTypes
    if enabled {
      observers = types.map { type in
        HKObserverQuery(sampleType: type, predicate: nil) { _, complete, error in
          Task { @MainActor in
            defer { complete() }
            if error == nil {
              await self.reconcile()
            } else {
              self.cancel(await self.pendingRequests())
            }
          }
        }
      }
      for observer in observers { Health.store.execute(observer) }
      for type in types { _ = try? await Health.store.enableBackgroundDelivery(for: type, frequency: .immediate) }
    } else {
      for observer in observers { Health.store.stop(observer) }
      observers = []
      for type in types { _ = try? await Health.store.disableBackgroundDelivery(for: type) }
    }
  }
}
