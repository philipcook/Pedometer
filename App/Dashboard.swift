import HealthKit
import SwiftUI
import WidgetKit

struct Dashboard: View {
  @AppStorage(Store.milesKey, store: Store.preferences) private var milesOverride: Bool?
  @AppStorage(Store.showRefreshTimeKey, store: Store.preferences) private var showRefreshTime = true
  @Environment(\.scenePhase) private var phase
  @Environment(\.layoutDirection) private var direction
  @ScaledMetric(relativeTo: .largeTitle) private var dailySize = 64.0
  @ScaledMetric(relativeTo: .title) private var summarySize = 44.0
  @State private var selection = Selection(Date())
  @State private var report: Report?
  @State private var generation = 0
  @State private var currentDay = Calendar.current.startOfDay(for: Date())
  @State private var status: Access = .checking
  @State private var authorizing = false
  private enum Access { case checking, setup, ready, unavailable }

  private var isToday: Bool {
    selection.scale == .day && Calendar.current.isDateInToday(selection.date)
  }
  private var canAdvance: Bool { selection.interval(.current).end <= Date() }

  var body: some View {
    NavigationStack {
      VStack(spacing: 18) {
        Picker("Period", selection: $selection.scale) {
          ForEach(Scale.allCases, id: \.self) { scale in
            Text(LocalizedStringKey(scale.rawValue)).tag(scale)
          }
        }.pickerStyle(.segmented)
        HStack {
          arrow(-1)
          VStack(spacing: 3) {
            if isToday { Text("Today").font(.title2.bold()) }
            Text(selection.title(.current))
              .font(isToday ? .subheadline : .headline)
              .foregroundStyle(isToday ? .secondary : .primary)
              .multilineTextAlignment(.center).accessibilityIdentifier("periodTitle")
          }.frame(maxWidth: .infinity)
          arrow(1).disabled(!canAdvance)
        }
        ScrollView {
          Group {
            switch status {
            case .checking: ProgressView()
            case .setup: setup
            case .unavailable:
              ContentUnavailableView(
                "Health unavailable", systemImage: "heart.slash",
                description: Text("Apple Health is unavailable on this device."))
            case .ready:
              if let report { content(report) } else { ProgressView() }
            }
          }.frame(maxWidth: .infinity).padding(.vertical, 4)
        }.scrollIndicators(.hidden).id(selection)
      }
      .padding(.horizontal, 20)
      .background(Color(uiColor: .systemGroupedBackground))
      .contentShape(Rectangle())
      .simultaneousGesture(
        DragGesture(minimumDistance: 45).onEnded { value in
          let d = value.translation
          guard abs(d.width) > abs(d.height) * 1.5 else { return }
          move((d.width < 0) == (direction == .leftToRight) ? 1 : -1)
        }
      )
      .navigationTitle("Footnotes").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Menu {
            Toggle("Show Refresh Time", isOn: $showRefreshTime)
          } label: {
            Label("Settings", systemImage: "gearshape")
          }
        }
        ToolbarItem(placement: .topBarTrailing) {
          if !isToday { Button("Today") { today() } }
        }
      }
    }
    .tint(.teal)
    .onChange(of: showRefreshTime) { WidgetCenter.shared.reloadTimelines(ofKind: Store.kind) }
    .onOpenURL { if $0.host == "today" { today() } }
    .onChange(of: selection) {
      report = nil
      generation += 1
    }
    .onChange(of: phase) { if phase == .active { refreshClock() } }
    .onReceive(
      NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)
    ) { _ in refreshClock() }
    .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
      refreshClock()
    }
    .task(id: generation) {
      await load()
      while !Task.isCancelled && phase == .active {
        let end = Calendar.current.dateInterval(of: .day, for: Date())!.end
        do { try await Task.sleep(for: .seconds(min(60, max(1, end.timeIntervalSinceNow)))) } catch
        { break }
        if !Calendar.current.isDateInToday(currentDay) {
          refreshClock()
          break
        }
        if phase == .active && status == .ready && selection.interval(.current).end > Date() {
          await load()
        }
      }
    }
  }

  private func refreshClock() {
    let newDay = Calendar.current.startOfDay(for: Date())
    if newDay != currentDay {
      if Calendar.current.isDate(selection.date, inSameDayAs: currentDay) {
        selection = Selection(Date(), scale: selection.scale)
      }
      report = nil
      currentDay = newDay
    }
    generation += 1
  }

  private func today() { selection = Selection(Date()) }
  private func move(_ delta: Int) { selection.move(delta, calendar: .current, now: Date()) }

  private func arrow(_ delta: Int) -> some View {
    Button {
      move(delta)
    } label: {
      Image(systemName: delta < 0 ? "chevron.backward" : "chevron.forward")
        .font(.headline).frame(width: 44, height: 44)
        .background(.background, in: Circle())
    }.accessibilityLabel(delta < 0 ? "Previous period" : "Next period")
  }

  private var setup: some View {
    ContentUnavailableView {
      Label("Connect Apple Health", systemImage: "heart.text.square.fill")
    } description: {
      Text(
        "Allow read access to steps and walking and running distance. Footnotes keeps these readings on your iPhone."
      )
    } actions: {
      Button("Continue") {
        authorizing = true
        Task {
          do {
            try await Health.store.requestAuthorization(toShare: [], read: Health.types)
            generation += 1
          } catch { status = .unavailable }
          authorizing = false
        }
      }.buttonStyle(.borderedProminent).disabled(authorizing)
    }
  }

  private func load() async {
    let token = generation
    let requested = selection
    let calendar = Calendar.current
    if status != .ready {
      var demo = false
      #if DEBUG && targetEnvironment(simulator)
        demo = ProcessInfo.processInfo.arguments.contains("-synthetic")
      #endif
      if !demo {
        guard HKHealthStore.isHealthDataAvailable() else {
          status = .unavailable
          return
        }
        let state = try? await Health.store.statusForAuthorizationRequest(
          toShare: [], read: Health.types)
        guard !Task.isCancelled, token == generation else { return }
        guard state == .unnecessary else {
          status = .setup
          return
        }
        Task {
          for type in [Health.steps, Health.distance] {
            try? await Health.store.enableBackgroundDelivery(for: type, frequency: .immediate)
          }
        }
      }
      status = .ready
    }
    let result: Report
    if isToday {
      async let reading = Health.today()
      async let hours = Health.hourly(requested, calendar: calendar)
      let (todayReading, hourly) = await (reading, hours)
      result = Report(
        days: [Day(id: currentDay, totals: todayReading?.totals ?? Totals())],
        hours: hourly, miles: todayReading?.miles ?? false,
        refreshed: todayReading?.refreshed ?? Date())
    } else {
      result = await Health.report(requested, calendar: calendar)
    }
    guard !Task.isCancelled, token == generation, requested == selection else { return }
    if isToday && !result.totals.empty && result.refreshed != report?.refreshed {
      WidgetCenter.shared.reloadTimelines(ofKind: Store.kind)
    }
    report = result
  }

  @ViewBuilder private func content(_ data: Report) -> some View {
    let daily = selection.scale == .day
    let total = data.totals
    let average = data.average
    let miles = milesOverride ?? data.miles
    VStack(spacing: 14) {
      metric("Steps", "shoeprints.fill", .mint, total.stepText, daily ? nil : average.stepText)
      Button {
        milesOverride = !miles
        WidgetCenter.shared.reloadTimelines(ofKind: Store.kind)
      } label: {
        metric(
          "Distance", "location.fill", .cyan, total.distance(miles),
          daily ? nil : average.distance(miles))
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityHint(miles ? "Switch to kilometres" : "Switch to miles")
      if showRefreshTime && !total.empty {
        RefreshTimeLabel(refreshed: data.refreshed).font(.footnote)
      }
      if !total.complete {
        Text(
          "A dash means no reading is available. Check Health access in Settings if you expected data."
        )
        .font(.footnote).foregroundStyle(.secondary)
      }
      if daily {
        let hourRanks = data.hourStepRanks
        LazyVStack(spacing: 0) {
          ForEach(data.hours) { hour in
            HStack {
              HStack(spacing: 7) {
                Text(hourLabel(hour.id, hours: data.hours))
                if let rank = hourRanks[hour.id] {
                  Image(systemName: "trophy.fill")
                    .foregroundStyle(trophyColor(rank))
                    .accessibilityLabel("Step ranking \(rank)")
                }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              Text(hour.totals.stepText).accessibilityLabel("Steps \(hour.totals.stepText)")
              Text(hour.totals.distance(miles)).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.subheadline.monospacedDigit()).padding(.vertical, 14)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("hourlyDetailRow")
            Divider()
          }
        }.padding(.horizontal, 16).background(.background, in: RoundedRectangle(cornerRadius: 22))
      } else {
        let rows = data.rows(selection.scale, calendar: .current)
        let stepRanks = data.stepRanks(selection.scale, calendar: .current)
        LazyVStack(spacing: 0) {
          ForEach(rows) { row in
            Button {
              selection = selection.detailSelection(for: row.id)
            } label: {
              VStack(spacing: 0) {
                HStack {
                  HStack(spacing: 7) {
                    Text(
                      row.id.formatted(
                        selection.scale == .year
                          ? .dateTime.month(.wide) : .dateTime.weekday().day().month())
                    )
                    if let rank = stepRanks[row.id] {
                      Image(systemName: "trophy.fill")
                        .foregroundStyle(trophyColor(rank))
                        .accessibilityLabel("Step ranking \(rank)")
                    }
                  }
                  .frame(maxWidth: .infinity, alignment: .leading)
                  Text(row.totals.stepText).accessibilityLabel("Steps \(row.totals.stepText)")
                  Text(row.totals.distance(miles)).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.subheadline.monospacedDigit()).padding(.vertical, 14)
                .accessibilityElement(children: .combine)
                Divider()
              }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("detailRow")
            .accessibilityHint(selection.scale == .year ? "Open Month view" : "Open Day view")
          }
        }.padding(.horizontal, 16).background(.background, in: RoundedRectangle(cornerRadius: 22))
      }
    }
  }

  private func trophyColor(_ rank: Int) -> Color {
    switch rank {
    case 1: Color(red: 0.83, green: 0.66, blue: 0.18)
    case 2: Color(red: 0.62, green: 0.65, blue: 0.68)
    default: Color(red: 0.72, green: 0.43, blue: 0.20)
    }
  }

  private func hourLabel(_ date: Date, hours: [Hour]) -> String {
    let label = date.formatted(date: .omitted, time: .shortened)
    let matching = hours.filter { $0.id.formatted(date: .omitted, time: .shortened) == label }
    guard matching.count > 1,
      let occurrence = matching.firstIndex(where: { $0.id == date })
    else { return label }
    return "\(label) (\(occurrence + 1))"
  }

  private func metric(
    _ title: LocalizedStringKey, _ icon: String, _ tint: Color, _ value: String, _ average: String?
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label {
        Text(title).font(.headline)
      } icon: {
        Image(systemName: icon).foregroundStyle(.black).frame(width: 34, height: 34).background(
          tint, in: Circle())
      }
      Text(value).font(
        .system(size: average == nil ? dailySize : summarySize, weight: .bold, design: .rounded)
      )
      .monospacedDigit().lineLimit(1).minimumScaleFactor(0.42)
      if let average {
        Text("Daily average  \(average)").foregroundStyle(.secondary).font(.subheadline)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading).padding(22)
    .background(.background, in: RoundedRectangle(cornerRadius: 26))
    .accessibilityElement(children: .combine)
  }
}
