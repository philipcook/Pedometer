import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
  let date: Date
  let reading: Reading?
}

struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> Entry { Entry(date: Date(), reading: nil) }
  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    let now = Date()
    if context.isPreview {
      completion(
        Entry(
          date: now,
          reading: Reading(
            period: Calendar.current.dateInterval(of: .day, for: now)!, started: now,
            refreshed: now, totals: Totals(steps: 8432, metres: 6240), miles: false)))
    } else {
      completion(Entry(date: now, reading: Store.update()))
    }
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    Task {
      let reading = await Health.today()
      let now = Date()
      let interval = Calendar.current.dateInterval(of: .day, for: now)!
      let current = Entry(date: now, reading: reading?.period == interval ? reading : nil)
      var entries = [current]
      if let reading = current.reading {
        let showAt = updateLabelDate(for: reading.refreshed)
        if showAt > now && showAt < interval.end {
          entries.append(Entry(date: showAt, reading: reading))
        }
      }
      entries.append(Entry(date: interval.end, reading: nil))
      completion(
        Timeline(
          entries: entries, policy: .after(min(interval.end, now.addingTimeInterval(1200)))
        ))
    }
  }
}

struct ActivityFace: View {
  @AppStorage(Store.milesKey, store: Store.preferences) private var milesOverride: Bool?
  @Environment(\.widgetFamily) var family
  let entry: Entry
  var body: some View {
    let reading = entry.reading
    let steps = reading?.totals.stepText ?? "—"
    let distance = reading.map { $0.totals.distance(milesOverride ?? $0.miles) } ?? "—"
    VStack(alignment: .leading, spacing: 3) {
      if family == .accessoryRectangular {
        Label(steps, systemImage: "shoeprints.fill").accessibilityLabel("Steps \(steps)")
        Label(distance, systemImage: "location.fill").accessibilityLabel("Distance \(distance)")
      } else if family == .systemMedium {
        HStack(spacing: 14) {
          metric("Steps", "shoeprints.fill", steps, .mint)
          metric("Distance", "location.fill", distance, .cyan)
        }
      } else {
        metric("Steps", "shoeprints.fill", steps, .mint)
        if reading != nil {
          Spacer(minLength: 0)
        }
        metric("Distance", "location.fill", distance, .cyan)
      }
      if let reading, entry.date >= updateLabelDate(for: reading.refreshed) {
        Text("Updated \(reading.refreshed.formatted(date:.omitted,time:.shortened))")
          .font(family == .systemSmall ? .caption : .caption2).foregroundStyle(.secondary)
      }
    }
    .font(.headline).lineLimit(1).minimumScaleFactor(0.6)
    .frame(maxWidth: .infinity, alignment: .leading)
    .privacySensitive()
    .widgetURL(URL(string: "healthview://today"))
    .containerBackground(for: .widget) { Color(white: 0.075) }
    .environment(\.colorScheme, family == .accessoryRectangular ? colorScheme : .dark)
  }
  @Environment(\.colorScheme) var colorScheme

  func metric(_ label: LocalizedStringKey, _ icon: String, _ value: String, _ color: Color)
    -> some View
  {
    VStack(alignment: .leading, spacing: 0) {
      Label(label, systemImage: icon)
        .font(family == .systemSmall ? .subheadline.bold() : .caption.bold())
        .foregroundStyle(color)
        .widgetAccentable()
      Text(value).font(
        .system(family == .systemSmall ? .title : .largeTitle, design: .rounded, weight: .bold))
    }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
  }
}

@main struct ActivityWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: Store.kind, provider: Provider()) { ActivityFace(entry: $0) }
      .configurationDisplayName("Steps and distance")
      .description("See today’s activity at a glance.")
      .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
  }
}
