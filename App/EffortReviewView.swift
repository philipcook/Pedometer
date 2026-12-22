import SwiftUI

struct EffortReviewView: View {
  @Bindable var review: EffortReview
  var probe = false

  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var phase
  @State private var ready = false
  @State private var busy = false
  @State private var loadFailed = false
  @State private var message: String?
  @State private var selected: UUID?
  @State private var handledRoute = -1

  var body: some View {
    NavigationStack {
      List {
        Section {
          Toggle("Enable Workout Review", isOn: Binding(
            get: { review.settings.enabled },
            set: { enabled in Task { await setEnabled(enabled) } }))
            .disabled(!ready || busy)
        } footer: {
          Text("Footnotes reads workouts and effort from Apple Health when you enable review.")
        }
        if review.settings.enabled {
          if busy { ProgressView("Checking Health…") }
          if loadFailed {
            ContentUnavailableView(
              "Workouts unavailable", systemImage: "heart.slash",
              description: Text("Unlock your iPhone and check Health access, then refresh."))
          } else {
            filters
            sessions
          }
          if probe && EffortReminders.available { reminderSettings }
          Button("Refresh") { Task { await refresh() } }.disabled(busy)
        }
        if !ready && loadFailed {
          Button("Retry") { Task { await prepare() } }
        }
      }
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .navigationDestination(item: $selected) { id in
        if let row = review.available.first(where: { $0.id == id }) {
          EffortSessionView(
            row: row, probe: probe,
            hasRatedSession: (review.available + review.dismissed).contains { $0.state == .rated },
            confirmRating: { await confirmRating(id) },
            refresh: {
              await refresh()
              selected = nil
            })
        } else {
          ContentUnavailableView("Workout unavailable", systemImage: "figure.walk")
        }
      }
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
      .refreshable { await refresh() }
    }
    .task { await prepare() }
    .onChange(of: review.routeRevision) { _, _ in
      Task { await prepare() }
    }
    .onChange(of: phase) { _, phase in
      if phase == .active { Task { await prepare() } }
    }
    .onReceive(NotificationCenter.default.publisher(
      for: UIApplication.protectedDataWillBecomeUnavailableNotification)
    ) { _ in
      review.clear()
      selected = nil
    }
    .onReceive(NotificationCenter.default.publisher(
      for: UIApplication.protectedDataDidBecomeAvailableNotification)
    ) { _ in
      Task { await prepare() }
    }
    .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
      Task { await refresh() }
    }
    .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
      Task { await refresh() }
    }
    .alert("Workout Effort", isPresented: Binding(
      get: { message != nil }, set: { if !$0 { message = nil } })
    ) {
      Button("OK") { message = nil }
    } message: {
      Text(message ?? "")
    }
  }

  private var title: LocalizedStringKey {
    #if DEBUG
      if probe { return "Workout Effort Probe" }
    #endif
    return "Workout Effort"
  }

  private var filters: some View {
    Section("Filters") {
      Picker("Source", selection: Binding(
        get: { review.settings.source },
        set: { source in update { try review.filter(source: source, activity: review.settings.activity) } }
      )) {
        Text("All Sources").tag(nil as String?)
        ForEach(sources, id: \.sourceID) { row in
          Text(row.sourceName).tag(Optional(row.sourceID))
        }
        if let source = review.settings.source, !sources.contains(where: { $0.sourceID == source }) {
          Text("Selected Source Unavailable").tag(Optional(source))
        }
      }
      Picker("Workout Type", selection: Binding(
        get: { review.settings.activity },
        set: { activity in update { try review.filter(source: review.settings.source, activity: activity) } }
      )) {
        Text("All Types").tag(nil as UInt?)
        ForEach(activities, id: \.activity) { row in
          Text(row.activityName).tag(Optional(row.activity))
        }
        if let activity = review.settings.activity, !activities.contains(where: { $0.activity == activity }) {
          Text("Selected Type Unavailable").tag(Optional(activity))
        }
      }
    }
  }

  private var reminderSettings: some View {
    Section("Debug Reminders") {
      Toggle("Workout Effort Reminders", isOn: Binding(
        get: { review.settings.reminderMinutes != nil },
        set: { enabled in Task { await setReminders(enabled) } }))
        .disabled(review.settings.confirmedWorkout == nil || busy)
      if review.settings.reminderMinutes != nil {
        Picker("Reminder Delay", selection: Binding(
          get: { review.settings.reminderMinutes ?? 15 },
          set: { minutes in update { try review.setReminders(minutes: minutes) } }
        )) {
          ForEach([5, 15, 30, 60], id: \.self) { minutes in
            Text("\(minutes) min").tag(minutes)
          }
        }
      }
      if review.settings.confirmedWorkout == nil {
        Text("Compare a rating created outside Footnotes with Fitness and confirm it from its workout details.")
          .foregroundStyle(.secondary)
      } else {
        Text("Health access and sync affect which ratings are visible when a reminder is scheduled.")
          .foregroundStyle(.secondary)
      }
    }
  }

  private func confirmRating(_ id: UUID) async {
    guard await WorkoutEffortHealth.seesExternalRating(for: id) else {
      message = String(localized: "Footnotes couldn’t verify a rating from another app for this workout.")
      return
    }
    update { try review.confirmRatedWorkout(id) }
    selected = nil
  }

  private func setReminders(_ enabled: Bool) async {
    do {
      if enabled {
        guard let known = review.settings.confirmedWorkout,
          await WorkoutEffortHealth.seesExternalRating(for: known)
        else {
          message = String(localized: "Confirm a rating from Fitness before turning on reminders.")
          return
        }
        guard try await EffortReminders.shared.authorize() else {
          message = String(localized: "Allow Footnotes notifications in Settings to receive reminders.")
          return
        }
      }
      try review.setReminders(minutes: enabled ? 15 : nil)
      await EffortReminders.shared.reconcile()
    } catch {
      message = String(localized: "Couldn’t update Workout Effort reminders.")
    }
  }

  private var sources: [EffortRow] {
    Dictionary(grouping: review.available + review.dismissed, by: \.sourceID)
      .values.compactMap(\.first).sorted {
        ($0.sourceName, $0.sourceID) < ($1.sourceName, $1.sourceID)
      }
  }

  private var activities: [EffortRow] {
    Dictionary(grouping: review.available + review.dismissed, by: \.activity)
      .values.compactMap(\.first).sorted {
        ($0.activityName, $0.activity) < ($1.activityName, $1.activity)
      }
  }

  @ViewBuilder private var sessions: some View {
    let rated = review.visible.filter { $0.state == .rated }
    let recent = review.visible.filter { $0.state != .rated }
    Section {
      ForEach(recent) { workout($0) }
      if recent.isEmpty && rated.isEmpty && !busy {
        Text("No workouts visible for the selected filters in the last seven days. Check Health access if you expected a workout.")
          .foregroundStyle(.secondary)
      }
    } header: {
      Text("Recent Sessions")
    } footer: {
      Text("Health access affects which workouts and scores Footnotes can see.")
    }
    if !rated.isEmpty {
      Section("Recently Rated") { ForEach(rated) { workout($0) } }
    }
    if !review.dismissed.isEmpty {
      Section {
        NavigationLink("Dismissed Workouts") {
          List(review.dismissed) { row in
            VStack(alignment: .leading) {
              EffortRowLabel(row: row)
              Button("Restore") { update { try review.restore(row.id) } }
            }
          }
          .navigationTitle("Dismissed Workouts")
        }
      }
    }
  }

  private func workout(_ row: EffortRow) -> some View {
    Button {
      selected = row.id
    } label: {
      EffortRowLabel(row: row)
    }
    .accessibilityIdentifier("effortWorkout")
    .swipeActions(allowsFullSwipe: false) {
      Button {
        update { try review.dismiss(row) }
      } label: {
        Label("Dismiss", systemImage: "eye.slash")
      }.tint(.gray)
    }
    .contextMenu {
      Button("Dismiss", systemImage: "eye.slash") { update { try review.dismiss(row) } }
    }
  }

  private func prepare() async {
    do {
      try review.loadPreferences()
      ready = true
      loadFailed = false
      await refresh()
    } catch {
      review.clear()
      ready = false
      loadFailed = true
    }
  }

  private func setEnabled(_ enabled: Bool) async {
    if !enabled {
      update { try review.disable() }
      loadFailed = false
      return
    }
    busy = true
    defer { busy = false }
    do {
      #if DEBUG && targetEnvironment(simulator)
        if !ProcessInfo.processInfo.arguments.contains("-synthetic") {
          try await WorkoutEffortHealth.requestReadAccess()
        }
      #else
        try await WorkoutEffortHealth.requestReadAccess()
      #endif
      try review.enable()
    } catch {
      message = String(localized: "Couldn’t enable workout review. Check Health access and try again.")
      return
    }
    busy = false
    await refresh()
  }

  private func refresh() async {
    guard !busy, review.settings.enabled else { return }
    busy = true
    defer { busy = false }
    do {
      guard UIApplication.shared.isProtectedDataAvailable else {
        throw CocoaError(.fileReadNoPermission)
      }
      try await review.refresh(now: Date(), calendar: .current)
      if review.routeRevision != handledRoute {
        handledRoute = review.routeRevision
        selected = review.visible.first {
          $0.id == review.requestedWorkout && $0.state == .noVisibleScore
        }?.id
      }
      loadFailed = false
    } catch is CancellationError {
      // Locking or closing the view can invalidate a refresh.
    } catch {
      review.clear()
      loadFailed = true
    }
  }

  private func update(_ operation: () throws -> Void) {
    do {
      try operation()
      if EffortReminders.available { Task { await EffortReminders.shared.reconcile() } }
    }
    catch { message = String(localized: "Couldn’t update workout review settings.") }
  }
}

private struct EffortRowLabel: View {
  let row: EffortRow

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(row.activityName).font(.headline)
      Text(row.sourceName)
      Text(row.start.formatted(date: .abbreviated, time: .shortened))
      Text(Duration.seconds(row.duration).formatted(.units(
        allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2)))
    }
    .foregroundStyle(.primary)
    .accessibilityElement(children: .combine)
  }
}

private struct EffortSessionView: View {
  let row: EffortRow
  let probe: Bool
  let hasRatedSession: Bool
  let confirmRating: () async -> Void
  let refresh: () async -> Void

  var body: some View {
    List {
      Section {
        EffortRowLabel(row: row)
        switch row.state {
        case .rated: Text("Effort visible for this workout.")
        case .partial: Text("Effort is visible for part of this workout. Check the session in Fitness.")
        case .unavailable: Text("Effort couldn’t be checked. Check Health access and refresh.")
        case .noVisibleScore: Text("No effort visible. If you’ve already rated this workout, check Health access.")
        }
      }
      if row.state != .rated {
        Section {
          Text("In Fitness, open Sessions and find this workout by date and start time. Review or add effort there, then return to Footnotes.")
          Button("Refresh") { Task { await refresh() } }
        }
      }
      #if DEBUG && !targetEnvironment(simulator)
        if probe {
          EffortProbeAssociation(workoutID: row.id)
          if row.state == .rated && EffortReminders.available {
            Button("Confirm This Rating Matches Fitness") { Task { await confirmRating() } }
          }
          if row.state == .noVisibleScore {
            if hasRatedSession {
              EffortProbe(workoutID: row.id, didSave: refresh)
            } else {
              Text("Compare a known rated session in Fitness before trying to save effort.")
            }
          }
        }
      #endif
    }
    .navigationTitle("Workout")
  }
}
