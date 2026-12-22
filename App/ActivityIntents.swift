import AppIntents
import Foundation
import UIKit
import WidgetKit

struct GetStepsTodayIntent: AppIntent {
  static let title: LocalizedStringResource = "Get Today’s Steps"
  static let description = IntentDescription("Returns the number of steps recorded in Health today. While locked, uses today’s last saved reading.")
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult & ReturnsValue<Int> {
    let reading = try await todayReading(for: \.steps)
    return .result(value: try reading.totals.shortcutSteps())
  }
}

struct GetDistanceTodayIntent: AppIntent {
  static let title: LocalizedStringResource = "Get Today’s Distance"
  static let description = IntentDescription(
    "Returns today’s walking and running distance in the unit shown in Footnotes. While locked, uses today’s last saved reading.")
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult & ReturnsValue<Measurement<UnitLength>> {
    let reading = try await todayReading(for: \.metres)
    let miles = Store.preferences?.object(forKey: Store.milesKey) as? Bool ?? reading.miles
    return .result(value: try reading.totals.shortcutDistance(miles: miles))
  }
}

struct GetLastRefreshTimeIntent: AppIntent {
  static let title: LocalizedStringResource = "Get Last Refresh Time"
  static let description = IntentDescription(
    "Returns when today’s saved activity was last refreshed without requesting new data.")
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult & ReturnsValue<Date> {
    let saved = Store.update()
    return .result(value: try Self.refreshTime(saved, today: Selection(Date()).interval(.current)))
  }

  static func refreshTime(_ saved: Reading?, today: DateInterval) throws -> Date {
    guard let saved, saved.period == today, !saved.totals.empty else {
      throw ActivityIntentError.noSnapshot
    }
    return saved.refreshed
  }
}

struct RefreshActivityIntent: AppIntent {
  static let title: LocalizedStringResource = "Refresh Activity"
  static let description = IntentDescription(
    "Refreshes today’s steps and distance from Health, requests a widget update and returns the refresh time. Requires an unlocked iPhone.")
  static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

  func perform() async throws -> some IntentResult & ReturnsValue<Date> {
    guard await UIApplication.shared.isProtectedDataAvailable else {
      throw ActivityIntentError.locked
    }
    let live = try await liveReading()
    guard await UIApplication.shared.isProtectedDataAvailable else {
      throw ActivityIntentError.locked
    }
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-synthetic") {
        return .result(value: live.refreshed)
      }
    #endif
    let refreshed = try Self.save(live) { reading in
      _ = Store.update(reading)
      // Store can return an in-memory fallback if persistence failed.
      return Store.update()
    }
    WidgetCenter.shared.reloadTimelines(ofKind: Store.kind)
    return .result(value: refreshed)
  }

  static func save(_ live: Reading, persist: (Reading) -> Reading?) throws -> Date {
    guard live.totals.complete else { throw ActivityIntentError.incomplete }
    guard let saved = persist(live), saved.period == live.period,
      saved.started >= live.started, saved.totals.complete
    else { throw ActivityIntentError.saveFailed }
    return saved.refreshed
  }
}

private func liveReading() async throws -> Reading {
  let start = Date()
  let calendar = Calendar.current
  let selection = Selection(start)
  let period = selection.interval(calendar)
  let report = await Health.report(selection, calendar: calendar, includeHourly: false)
  guard period == Selection(Date()).interval(.current) else {
    throw ActivityIntentError.dayChanged
  }
  return Reading(
    period: period, started: start, refreshed: report.refreshed,
    totals: report.totals, miles: report.miles)
}

private func todayReading(for metric: KeyPath<Totals, Double?>) async throws -> Reading {
  if await UIApplication.shared.isProtectedDataAvailable {
    let live = try await liveReading()
    // Keep missing live values distinct from a locked database.
    let stillAvailable = await UIApplication.shared.isProtectedDataAvailable
    if live.totals[keyPath: metric] != nil || stillAvailable {
      #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-synthetic") { return live }
      #endif
      _ = Store.update(live)
      return live
    }
  }
  return try lockedReading(Store.update(), for: metric, today: Selection(Date()).interval(.current))
}

func lockedReading(_ saved: Reading?, for metric: KeyPath<Totals, Double?>, today: DateInterval)
  throws -> Reading
{
  guard let saved, saved.period == today, saved.totals[keyPath: metric] != nil else {
    throw ActivityIntentError.noSnapshot
  }
  return saved
}

extension Totals {
  func shortcutSteps() throws -> Int {
    guard let steps else { throw ActivityIntentError.steps }
    return Int(steps.rounded())
  }

  func shortcutDistance(miles: Bool) throws -> Measurement<UnitLength> {
    guard let metres else { throw ActivityIntentError.distance }
    return Measurement(value: metres, unit: UnitLength.meters)
      .converted(to: miles ? .miles : .kilometers)
  }
}

private enum ActivityIntentError: Error, CustomLocalizedStringResourceConvertible {
  case steps, distance, dayChanged, noSnapshot, locked, incomplete, saveFailed

  var localizedStringResource: LocalizedStringResource {
    switch self {
    case .locked: "Unlock your iPhone and run Refresh Activity again."
    case .incomplete: "Couldn’t refresh both steps and distance. Check Health access in Footnotes."
    case .saveFailed: "Couldn’t save today’s activity. Run Refresh Activity again."
    case .noSnapshot: "No reading saved for today. Unlock your iPhone and refresh Footnotes."
    case .steps: "Today’s steps are unavailable. Check Health access in Footnotes."
    case .distance: "Today’s distance is unavailable. Check Health access in Footnotes."
    case .dayChanged: "The day changed during the request. Run the action again."
    }
  }
}
