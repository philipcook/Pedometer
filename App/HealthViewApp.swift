import HealthKit
import SwiftUI
import WidgetKit

@main struct HealthViewApp: App {
  @UIApplicationDelegateAdaptor(ActivityDelegate.self) private var delegate

  var body: some Scene {
    WindowGroup { Dashboard() }
  }
}

final class ActivityDelegate: NSObject, UIApplicationDelegate {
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
    return true
  }
}
