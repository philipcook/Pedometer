import HealthKit
import SwiftUI
import UserNotifications
import WidgetKit

@main struct HealthViewApp: App {
  @UIApplicationDelegateAdaptor(ActivityDelegate.self) private var delegate

  var body: some Scene {
    WindowGroup { Dashboard() }
  }
}

final class ActivityDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    guard HKHealthStore.isHealthDataAvailable() else { return true }
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-synthetic") { return true }
    #endif
    let descriptors = [Health.steps, Health.distance].map {
      HKQueryDescriptor(sampleType: $0, predicate: nil)
    }
    let observer = HKObserverQuery(queryDescriptors: descriptors) { _, _, complete, error in
      guard error == nil else {
        complete()
        return
      }
      Task {
        defer { complete() }
        let previous = Store.update()
        let current = await Health.today()
        if current?.period != previous?.period || current?.totals != previous?.totals {
          WidgetCenter.shared.reloadTimelines(ofKind: Store.kind)
        }
      }
    }
    Health.store.execute(observer)
    UNUserNotificationCenter.current().delegate = self
    Task { await EffortReminders.shared.reconcile() }
    return true
  }

  func applicationProtectedDataDidBecomeAvailable(_ application: UIApplication) {
    Task { await EffortReminders.shared.resume() }
  }

  func applicationProtectedDataWillBecomeUnavailable(_ application: UIApplication) {
    Task { await EffortReminders.shared.suspend() }
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    guard EffortReminders.owns(notification.request.identifier) else { return [] }
    return await EffortReminders.available ? [.banner, .sound] : []
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
    await EffortReminders.shared.open(request: response.notification.request.identifier)
  }
}
