import HealthKit
import SwiftUI
import WidgetKit

struct Dashboard: View {
  @AppStorage(Store.milesKey, store: Store.preferences) private var milesOverride: Bool?
  @AppStorage(Store.showRefreshTimeKey, store: Store.preferences) private var showRefreshTime = true
  @AppStorage("hideEmptyHours") private var hideEmptyHours = false
  @AppStorage("showActivitySummary") private var showActivitySummary = true
  @Environment(\.scenePhase) private var phase
  @Environment(\.layoutDirection) private var direction
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .title) private var metricSize = 32.0
  @State private var selection = Selection(Date())
  @State private var report: Report?
  @State private var detailSort: DetailSort = .chronological
  @State private var orderedHours: [Hour] = []
  @State private var orderedRows: [Day] = []
  @State private var generation = 0
  @State private var currentDay = Calendar.current.startOfDay(for: Date())
  @State private var status: Access = .checking
  @State private var authorizing = false
  @State private var prototypeUnlocked = false
  @State private var pendingSelection: Selection?
  @State private var showUnlock = false
  @State private var effortReview = EffortReview.shared
  private enum Access { case checking, setup, ready, unavailable }

  #if DEBUG
    private var showsEffortProbe: Bool {
      #if targetEnvironment(simulator)
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-synthetic") && arguments.contains("-effort-probe")
      #else
        return true
      #endif
    }
  #endif

  private var purchasePrototype: Bool {
    #if DEBUG
      ProcessInfo.processInfo.arguments.contains("-purchase-poc")
    #else
      false
    #endif
  }

  private var isToday: Bool {
    selection.scale == .day && Calendar.current.isDateInToday(selection.date)
  }
  private var canAdvance: Bool { selection.interval(.current).end <= Date() }
  private var scaleSelection: Binding<Scale> {
    Binding {
      selection.scale
    } set: { scale in
      var next = selection
      next.scale = scale
      select(next)
    }
  }

  var body: some View {
    @Bindable var effort = effortReview
    NavigationStack {
      VStack(spacing: 18) {
        Picker("Period", selection: scaleSelection) {
          ForEach(Scale.allCases, id: \.self) { scale in
            let locked = purchasePrototype && !prototypeUnlocked
              && (scale == .month || scale == .year)
            (Text(scale.localizedTitle)
              + (locked ? Text(" ") + Text(Image(systemName: "lock.fill")) : Text("")))
            .accessibilityLabel(scale.localizedTitle)
            .tag(scale)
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
            Toggle("Hide Empty Hours", isOn: $hideEmptyHours)
            Toggle("Show Activity Summary", isOn: $showActivitySummary)
            Button("Workout Effort", systemImage: "figure.strengthtraining.traditional") {
              effort.open()
            }
            #if DEBUG
              if showsEffortProbe {
                Button("Workout Effort Probe", systemImage: "stethoscope") {
                  effort.open(as: .probe)
                }
              }
            #endif
          } label: {
            Label("Settings", systemImage: "gearshape")
          }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Menu {
            Picker("Sort details", selection: $detailSort) {
              Text("Chronological").tag(DetailSort.chronological)
              Text("Steps: highest first").tag(DetailSort.steps)
            }
            .pickerStyle(.inline)
          } label: {
            Label("Sort details", systemImage: "arrow.up.arrow.down")
          }
        }
      }
    }
    .tint(.teal)
    .sheet(item: $effort.presentation) { presentation in
      EffortReviewView(review: effort, probe: presentation == .probe)
    }
    .sheet(isPresented: $showUnlock, onDismiss: { pendingSelection = nil }) {
      unlockSheet
    }
    .onChange(of: showRefreshTime) { WidgetCenter.shared.reloadTimelines(ofKind: Store.kind) }
    .onChange(of: showActivitySummary) {
      if !showActivitySummary {
        Task { await ActivitySummaryService.shared.cancelAll() }
      }
    }
    .onOpenURL { if $0.host == "today" { today() } }
    .onChange(of: selection) {
      report = nil
      orderedHours = []
      orderedRows = []
      generation += 1
    }
    .onChange(of: detailSort) { updateDetailRows() }
    .onChange(of: hideEmptyHours) { updateDetailRows() }
    .onChange(of: phase) {
      guard phase == .active else { return }
      refreshClock()
      if EffortReminders.available { Task { await EffortReminders.shared.resume() } }
    }
    .onReceive(
      NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)
    ) { _ in refreshClock() }
    .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
      refreshClock()
      if EffortReminders.available { Task { await EffortReminders.shared.reconcile() } }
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
  private func move(_ delta: Int) {
    var next = selection
    next.move(delta, calendar: .current, now: Date())
    if next != selection { select(next) }
  }

  private func select(_ next: Selection) {
    let calendar = Calendar.current
    let isFree = (next.scale == .day || next.scale == .week)
      && next.interval(calendar).contains(Date())
    if purchasePrototype && !prototypeUnlocked && !isFree {
      pendingSelection = next
      showUnlock = true
    } else {
      selection = next
    }
  }

  private var unlockSheet: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 22) {
          Image(systemName: "calendar.badge.clock")
            .font(.system(size: 48))
            .foregroundStyle(.teal)
            .accessibilityHidden(true)
          VStack(spacing: 8) {
            Text("Unlock your activity history").font(.title.bold())
            Text("Explore earlier days and weeks, plus your monthly and yearly totals.")
              .foregroundStyle(.secondary)
          }
          .multilineTextAlignment(.center)
          VStack(alignment: .leading, spacing: 14) {
            Label("Browse all previous periods", systemImage: "calendar")
            Label("See monthly and yearly summaries", systemImage: "chart.bar")
            Label("One-time purchase, no subscription", systemImage: "checkmark.circle")
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(20)
          .background(.background, in: RoundedRectangle(cornerRadius: 20))
          Button {
            prototypeUnlocked = true
            if let pendingSelection { selection = pendingSelection }
            showUnlock = false
          } label: {
            Text("Simulate unlock").frame(maxWidth: .infinity)
          }
          .buttonStyle(.borderedProminent)
          .controlSize(.large)
          .accessibilityIdentifier("simulateUnlock")
          Text("Prototype only. No payment will be taken.")
            .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity)
      }
      .background(Color(uiColor: .systemGroupedBackground))
      .navigationTitle("Full history")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Not now") { showUnlock = false }
        }
      }
    }
  }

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
    updateDetailRows()
  }

  private func updateDetailRows() {
    guard let report else { return }
    orderedHours = detailSort.sorted(
      HourlyRows.visible(report.hours, hideEmpty: hideEmptyHours), date: \.id, totals: \.totals)
    orderedRows = detailSort.sorted(
      report.rows(selection.scale, calendar: .current), date: \.id, totals: \.totals)
  }

  @ViewBuilder private func content(_ data: Report) -> some View {
    let daily = selection.scale == .day
    let total = data.totals
    let average = data.average
    let miles = milesOverride ?? data.miles
    VStack(spacing: 14) {
      let layout = dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 12))
      layout {
        metric("Steps", "shoeprints.fill", .mint, total.stepText, daily ? nil : average.stepText)
          .accessibilityIdentifier("stepsMetric")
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
        .accessibilityIdentifier("distanceMetric")
        .accessibilityHint(miles ? "Switch to kilometres" : "Switch to miles")
      }
      if showRefreshTime && !total.empty {
        RefreshTimeLabel(refreshed: data.refreshed).font(.footnote)
      }
      if !total.complete {
        Text(
          "A dash means no reading is available. Check Health access in Settings if you expected data."
        )
        .font(.footnote).foregroundStyle(.secondary)
      }
      if showActivitySummary {
        ActivitySummary(
          request: ActivitySummaryRequest(
            selection: selection, days: data.days.filter { !$0.totals.empty },
            calendar: .current, locale: .current,
            allowPrevious: !purchasePrototype || prototypeUnlocked),
          refreshed: data.refreshed)
      }
      if daily {
        let hourRanks = data.hourStepRanks
        LazyVStack(spacing: 0) {
          ForEach(orderedHours) { hour in
            HStack {
              HStack(spacing: 7) {
                Text(hourLabel(hour.id, hours: data.hours))
                if let rank = hourRanks[hour.id] {
                  Image(systemName: "trophy.fill")
                    .foregroundStyle(trophyColor(rank))
                    .accessibilityLabel(Text("Step ranking \(rank)"))
                }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              Text(hour.totals.stepText).accessibilityLabel(
                Text("Steps \(hour.totals.stepText)")
              )
              Text(hour.totals.distance(miles)).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.subheadline.monospacedDigit()).padding(.vertical, 14)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(
              HourlyRows.isEmpty(hour.totals) ? "emptyHourlyDetailRow" : "hourlyDetailRow")
            Divider()
          }
        }.padding(.horizontal, 16).background(.background, in: RoundedRectangle(cornerRadius: 22))
      } else {
        let stepRanks = data.stepRanks(selection.scale, calendar: .current)
        LazyVStack(spacing: 0) {
          ForEach(orderedRows) { row in
            Button {
              select(selection.detailSelection(for: row.id))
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
                        .accessibilityLabel(Text("Step ranking \(rank)"))
                    }
                  }
                  .frame(maxWidth: .infinity, alignment: .leading)
                  Text(row.totals.stepText).accessibilityLabel(
                    Text("Steps \(row.totals.stepText)")
                  )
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
    VStack(alignment: .center, spacing: 10) {
      Label {
        Text(title).font(.headline)
      } icon: {
        Image(systemName: icon).foregroundStyle(.black).frame(width: 34, height: 34).background(
          tint, in: Circle())
      }
      Text(value)
        .font(.system(size: metricSize, weight: .bold, design: .rounded))
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
      if let average {
        Text("Daily average \(average)").foregroundStyle(.secondary).font(.subheadline)
      }
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity, alignment: .center).padding(16)
    .background(.background, in: RoundedRectangle(cornerRadius: 26))
    .accessibilityElement(children: .combine)
  }
}
