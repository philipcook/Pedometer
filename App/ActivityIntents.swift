import AppIntents
import Foundation

struct GetStepsTodayIntent: AppIntent {
  static let title: LocalizedStringResource = "Get Today’s Steps"
  static let description = IntentDescription("Returns the number of steps recorded in Health today.")
  static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

  func perform() async throws -> some IntentResult & ReturnsValue<Int> {
    let report = try await todayReport()
    return .result(value: try report.totals.shortcutSteps())
  }
}

struct GetDistanceTodayIntent: AppIntent {
  static let title: LocalizedStringResource = "Get Today’s Distance"
  static let description = IntentDescription(
    "Returns today’s walking and running distance in the unit shown in Footnotes.")
  static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

  func perform() async throws -> some IntentResult & ReturnsValue<Measurement<UnitLength>> {
    let report = try await todayReport()
    let miles = Store.preferences?.object(forKey: Store.milesKey) as? Bool ?? report.miles
    return .result(value: try report.totals.shortcutDistance(miles: miles))
  }
}

private func todayReport() async throws -> Report {
  let report = await Health.report(Selection(Date()), calendar: .current, includeHourly: false)
  guard report.days.first?.id == Calendar.current.startOfDay(for: Date()) else {
    throw ActivityIntentError.dayChanged
  }
  return report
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
  case steps, distance, dayChanged

  var localizedStringResource: LocalizedStringResource {
    switch self {
    case .steps: "Today’s steps are unavailable. Check Health access in Footnotes."
    case .distance: "Today’s distance is unavailable. Check Health access in Footnotes."
    case .dayChanged: "The day changed during the request. Run the action again."
    }
  }
}
