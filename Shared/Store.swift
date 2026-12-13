import Foundation

enum Store {
  static let kind = "HealthView.Today"
  private static let group = "group.com.philipcook.HealthView"
  static let preferences = UserDefaults(suiteName: group)
  static let milesKey = "displayDistanceInMiles"
  static let showRefreshTimeKey = "showRefreshTime"

  // Lock a separate file so atomic replacement cannot invalidate the cross-process lock.
  static func update(_ incoming: Reading? = nil) -> Reading? {
    let today = Calendar.current.dateInterval(of: .day, for: Date())!
    let fallback = Reading.choose(nil, incoming, today: today)
    guard
      let root = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: group)
    else { return fallback }
    let lock = open(root.appendingPathComponent("today.lock").path, O_CREAT | O_RDWR, 0o600)
    guard lock >= 0 else { return fallback }
    defer { close(lock) }
    guard flock(lock, LOCK_EX) == 0 else { return fallback }
    defer { flock(lock, LOCK_UN) }
    var file = root.appendingPathComponent("today.json")
    let old = try? JSONDecoder().decode(Reading.self, from: Data(contentsOf: file))
    let chosen = Reading.choose(old, incoming, today: today)
    if let chosen, chosen != old {
      do {
        try JSONEncoder().encode(chosen).write(
          to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
      } catch { return chosen }
    } else if chosen == nil && old != nil {
      try? FileManager.default.removeItem(at: file)
    }
    return chosen
  }
}
