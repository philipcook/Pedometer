import SwiftUI

struct RefreshTimeLabel: View {
  let refreshed: Date

  var body: some View {
    let time = refreshed.formatted(date: .omitted, time: .shortened)
    Label(time, systemImage: "clock")
      .labelStyle(.titleAndIcon)
      .foregroundStyle(.secondary)
      .accessibilityLabel(Text("Refreshed at \(time)", bundle: .main))
  }
}
