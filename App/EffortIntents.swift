import AppIntents
import UIKit

struct ReviewWorkoutsIntent: AppIntent {
  static let title: LocalizedStringResource = "Review Unrated Workouts"
  static let description = IntentDescription(
    "Opens recent workouts in Footnotes after Workout Review is enabled. Health access affects which sessions and effort scores are visible.")
  static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
  static let openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    guard UIApplication.shared.isProtectedDataAvailable else { throw EffortIntentError.locked }
    let review = EffortReview.shared
    try review.loadPreferences()
    try Self.requireOptIn(review.settings.enabled)
    review.presented = true
    return .result()
  }

  static func requireOptIn(_ enabled: Bool) throws {
    guard enabled else { throw EffortIntentError.disabled }
  }
}

private enum EffortIntentError: Error, CustomLocalizedStringResourceConvertible {
  case locked, disabled

  var localizedStringResource: LocalizedStringResource {
    switch self {
    case .locked: "Unlock your iPhone and run Review Unrated Workouts again."
    case .disabled: "Enable Workout Review in Footnotes settings first."
    }
  }
}
