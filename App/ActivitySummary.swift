import CryptoKit
import FoundationModels
import SwiftUI

struct ActivitySummaryRequest: Hashable {
  let selection: Selection
  let days: [Day]
  let calendar: Calendar
  let locale: Locale
  let allowPrevious: Bool
}

struct ActivitySummaryInput {
  let prompt: String
  let cacheKey: String
  let hasData: Bool

  init(request: ActivitySummaryRequest, previous: Report?) {
    let calendar = request.calendar
    let selection = request.selection
    let total = Totals.combine(request.days.map(\.totals))
    hasData = !total.empty
    let weekdayFormatter = DateFormatter()
    weekdayFormatter.calendar = calendar
    weekdayFormatter.locale = request.locale
    weekdayFormatter.timeZone = calendar.timeZone
    weekdayFormatter.setLocalizedDateFormatFromTemplate("EEEE")
    func periodName(_ selection: Selection, previous: Bool = false) -> String {
      switch selection.scale {
      case .day: return weekdayFormatter.string(from: selection.date)
      case .week: return previous ? "the previous week" : "the selected week"
      case .month, .year: return selection.title(calendar)
      }
    }
    var facts = ["Selected period: \(periodName(selection))."]
    if let steps = total.steps {
      facts.append("Steps in selected period: \(Totals(steps: steps).stepText).")
    }
    if let metres = total.metres {
      facts.append(
        metres > 0
          ? "Some distance was recorded."
          : "Distance is zero.")
    }

    func complete(_ days: [Day], in period: DateInterval) -> Bool {
      let expected = calendar.dateComponents([.day], from: period.start, to: period.end).day
      return days.count == expected && days.allSatisfy { $0.totals.steps != nil }
    }

    if selection.scale == .week || selection.scale == .month,
      let best = request.days.filter({ $0.totals.steps != nil })
        .max(by: { ($0.totals.steps ?? 0) < ($1.totals.steps ?? 0) }),
      let value = best.totals.steps
    {
      let label = selection.scale == .week
        ? weekdayFormatter.string(from: best.id)
        : best.id.formatted(.dateTime.weekday(.wide).day().month())
      facts.append(
        "Day with the highest recorded steps in selected period: \(label), \(Totals(steps: value).stepText) steps."
      )
    }

    if selection.scale == .year {
      let groups = Dictionary(grouping: request.days) {
        calendar.dateInterval(of: .month, for: $0.id)!.start
      }
      let months = groups.keys.sorted()
      for (earlier, later) in zip(months, months.dropFirst()) {
        guard let next = calendar.date(byAdding: .month, value: 1, to: earlier), next == later,
          let earlierDays = groups[earlier], let laterDays = groups[later],
          complete(earlierDays, in: calendar.dateInterval(of: .month, for: earlier)!),
          complete(laterDays, in: calendar.dateInterval(of: .month, for: later)!),
          let first = Totals.combine(earlierDays.map(\.totals)).steps,
          let second = Totals.combine(laterDays.map(\.totals)).steps
        else { continue }
        facts.append(Self.comparison(
          first: first, second: second,
          earlier: earlier.formatted(.dateTime.month(.wide)),
          later: later.formatted(.dateTime.month(.wide))))
      }
    }

    if let previous, let first = previous.totals.steps, let second = total.steps,
      let previousDate = calendar.date(byAdding: selection.scale.component, value: -1, to: selection.date)
    {
      let previousSelection = Selection(previousDate, scale: selection.scale)
      let comparable = selection.scale == .day
        || (complete(request.days, in: selection.interval(calendar))
          && complete(previous.days, in: previousSelection.interval(calendar)))
      if comparable {
        facts.append(Self.comparison(
          first: first, second: second, earlier: periodName(previousSelection, previous: true),
          later: periodName(selection)))
      }
    }
    if selection.scale == .day, let first = previous?.totals.metres, let second = total.metres {
      if second == first {
        facts.append("The selected day and the previous day have the same distance.")
      } else {
        let relation = second > first ? "more" : "less"
        facts.append("The selected day has \(relation) distance than the previous day.")
      }
    }
    prompt = facts.joined(separator: "\n")

    func records(_ days: [Day]) -> String {
      days.filter { !$0.totals.empty }.map {
        "\($0.id.timeIntervalSinceReferenceDate):\($0.totals.steps?.bitPattern.description ?? "-"):\($0.totals.metres?.bitPattern.description ?? "-")"
      }.joined(separator: "|")
    }
    // Hash raw readings as well as facts, so a change hidden by display rounding invalidates the cache.
    let identity = [
      "v3", selection.scale.rawValue, String(selection.interval(calendar).start.timeIntervalSinceReferenceDate),
      calendar.timeZone.identifier, request.locale.identifier, prompt,
      records(request.days), records(previous?.days ?? []),
    ].joined(separator: "\n")
    cacheKey = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  private static func comparison(first: Double, second: Double, earlier: String, later: String)
    -> String
  {
    let difference = Totals(steps: abs(second.rounded() - first.rounded())).stepText
    let relation = second.rounded() > first.rounded() ? "more" : "fewer"
    if first.rounded() == second.rounded() {
      return "\(later) and \(earlier) had the same displayed step count."
    }
    return "\(later) had \(difference) \(relation) steps than \(earlier)."
  }
}

actor ActivitySummaryService {
  enum SummaryError: Error { case unavailable, empty }
  private struct Entry: Codable {
    let key: String
    let text: String
  }
  private struct Flight {
    let id: UUID
    let task: Task<String, Error>
  }

  static let shared = ActivitySummaryService()
  private let file: URL
  private let generate: (String) async throws -> String
  private var entries: [Entry]?
  private var flights: [ActivitySummaryRequest: Flight] = [:]

  init(
    file: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("activity-summaries.json"),
    generate: @escaping (String) async throws -> String = { prompt in
      guard SystemLanguageModel.default.isAvailable else { throw SummaryError.unavailable }
      let session = LanguageModelSession(instructions: """
        Write one short, friendly paragraph of at most 60 words about the supplied activity facts.
        Sound encouraging and natural, not technical or overly enthusiastic. Prefer a specific
        comparison or most active day when supplied. Use only supplied facts and comparisons; do
        not calculate differences, invent facts, make health claims, suggest goals or give advice.
        Never mention missing data, availability, incomplete periods, or the data source.
        For day and week views, never include a full calendar date; use the provided weekday or
        period descriptions instead. Discuss steps and distance without distinguishing walking
        from running.
        Do not use headings or lists. Respond in the user's language.
        """)
      return try await session.respond(to: prompt).content
    }
  ) {
    self.file = file
    self.generate = generate
  }

  func summary(for input: ActivitySummaryInput) async throws -> String {
    guard input.hasData else { throw SummaryError.empty }
    if entries == nil {
      if FileManager.default.fileExists(atPath: file.path) {
        entries = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: file))
      } else {
        entries = []
      }
    }
    if let cached = entries?.first(where: { $0.key == input.cacheKey }) {
      return cached.text
    }
    let text = Self.paragraph(try await generate(input.prompt))
    try Task.checkCancellation()
    guard !text.isEmpty else { throw SummaryError.empty }
    var updated = entries ?? []
    updated.removeAll { $0.key == input.cacheKey }
    updated.append(Entry(key: input.cacheKey, text: text))
    try JSONEncoder().encode(updated).write(
      to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    var file = file
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try file.setResourceValues(values)
    entries = updated
    return text
  }

  func summary(for request: ActivitySummaryRequest, previous: Report?) async throws -> String {
    try await summary(for: ActivitySummaryInput(request: request, previous: previous))
  }

  func start(_ request: ActivitySummaryRequest) -> Task<String, Error> {
    guard !Task.isCancelled else { return Task { throw CancellationError() } }
    if let flight = flights[request] { return flight.task }
    let id = UUID()
    let task = Task {
      defer {
        if flights[request]?.id == id { flights[request] = nil }
      }
      let previous: Report?
      if request.allowPrevious,
        let date = request.calendar.date(
          byAdding: request.selection.scale.component, value: -1, to: request.selection.date)
      {
        previous = await Health.report(
          Selection(date, scale: request.selection.scale), calendar: request.calendar,
          includeHourly: false)
      } else {
        previous = nil
      }
      try Task.checkCancellation()
      return try await summary(for: request, previous: previous)
    }
    flights[request] = Flight(id: id, task: task)
    return task
  }

  func cancelAll() {
    for flight in flights.values { flight.task.cancel() }
    flights.removeAll()
  }

  static func paragraph(_ text: String) -> String {
    let words = text.split(whereSeparator: \.isWhitespace)
    let result = words.prefix(60).joined(separator: " ")
    return words.count > 60 ? result + "…" : result
  }
}

struct ActivitySummary: View {
  let request: ActivitySummaryRequest
  let refreshed: Date
  @State private var state: State = .loading
  @State private var displayedRequest: ActivitySummaryRequest?
  @State private var loadingMessage = Int.random(in: 0..<3)

  private struct RefreshID: Hashable {
    let request: ActivitySummaryRequest
    let refreshed: Date
  }

  private enum State {
    case loading, unavailable, failed
    case ready(String)
  }

  var body: some View {
    Group {
      switch state {
      case .loading:
        HStack(spacing: 8) {
          switch loadingMessage {
          case 0: Text("Checking the data…")
          case 1: Text("Looking over the stats…")
          default: Text("Counting your steps…")
          }
          ProgressView()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
      case .unavailable:
        Text("On-device summaries are unavailable on this device.")
      case .failed:
        Text("A summary isn’t available right now.")
      case .ready(let summary):
        Text(summary)
      }
    }
    .font(.system(.subheadline, design: .serif))
    .foregroundStyle(.primary)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(
      Color(uiColor: .secondarySystemFill), in: RoundedRectangle(cornerRadius: 22))
    .accessibilityIdentifier("activitySummary")
    .task(id: RefreshID(request: request, refreshed: refreshed)) {
      if displayedRequest != request {
        displayedRequest = request
        state = .loading
      }
      do {
        let task = await ActivitySummaryService.shared.start(request)
        let summary = try await task.value
        guard !Task.isCancelled else { return }
        state = .ready(summary)
      } catch ActivitySummaryService.SummaryError.unavailable {
        guard !Task.isCancelled else { return }
        state = .unavailable
      } catch {
        guard !Task.isCancelled else { return }
        state = .failed
      }
    }
  }
}
