import Foundation

struct EffortPreferences {
  struct Settings: Codable, Equatable {
    var enabled = false
    var source: String?
    var activity: UInt?
    var dismissed: [UUID: Date] = [:]
    var confirmedWorkout: UUID?
    var reminderMinutes: Int?

    func includes(_ row: EffortRow) -> Bool {
      dismissed[row.id] == nil && (source == nil || source == row.sourceID)
        && (activity == nil || activity == row.activity)
    }
  }

  var settings = Settings()
  let file: URL?

  mutating func load() throws {
    guard let file else { return }
    do {
      settings = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: file))
    } catch CocoaError.fileReadNoSuchFile {
      settings = Settings()
    }
  }

  mutating func update(_ change: (inout Settings) -> Void) throws {
    var next = settings
    change(&next)
    guard settings != next else { return }
    if let file {
      if next.enabled {
        try EffortStorage.write(next, to: file)
      } else {
        do { try FileManager.default.removeItem(at: file) }
        catch CocoaError.fileNoSuchFile {}
      }
    }
    settings = next
  }
}

enum EffortStorage {
  static func file(_ name: String) -> URL {
    URL.applicationSupportDirectory.appending(path: "WorkoutEffort", directoryHint: .isDirectory)
      .appending(path: name)
  }

  static func write(_ value: some Encodable, to file: URL) throws {
    var directory = file.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    try JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtection])
  }
}
