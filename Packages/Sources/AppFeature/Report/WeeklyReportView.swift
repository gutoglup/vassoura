import AutomationKit
import ComposableArchitecture
import DesignSystem
import SwiftUI

/// What the scheduled cleanup did in the last seven days. It only reads.
@Reducer
public struct WeeklyReportFeature {
  @ObservableState
  public struct State: Equatable {
    public var report: WeeklyReport?
    public var policy = AutomationPolicy()

    public init() {}
  }

  public enum Action: Equatable {
    case appeared
  }

  @Dependency(\.automation) var automation
  @Dependency(\.date) var date
  @Dependency(\.calendar) var calendar

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .appeared:
        state.policy = automation.policy()
        state.report = WeeklyReport(runs: automation.runs(), now: date.now, calendar: calendar)
        return .none
      }
    }
  }
}

/// The "Weekly Report" window.
public struct WeeklyReportRootView: View {
  public static let windowID = "weekly-report"

  @State private var store = Store(initialState: WeeklyReportFeature.State()) {
    WeeklyReportFeature()
  }
  private let mainWindowID: String
  @Environment(\.openWindow) private var openWindow

  public init(mainWindowID: String) {
    self.mainWindowID = mainWindowID
  }

  public var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        if let report = store.report {
          WeeklyReportView(report: report, policy: store.policy)
            .padding(Spacing.xLarge)
        }
      }
      Divider()
      BottomBar {
        Spacer()
        SettingsLink { Text("Automation Settings…") }
        Button("Open History") {
          Stores.app.send(.sectionSelected(.history))
          openWindow(id: mainWindowID)
        }
      }
    }
    .frame(minWidth: 640, minHeight: 520)
    .tint(Palette.accent)
    .onAppear { store.send(.appeared) }
  }
}

struct WeeklyReportView: View {
  let report: WeeklyReport
  let policy: AutomationPolicy

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.large) {
      header
      Text("What was removed").font(.headline)
      if report.nights.isEmpty {
        Text("Nothing was removed automatically this week.").detailStyle()
      }
      ForEach(report.nights, id: \.date) { night($0) }
      Text("Space used, against your limits").font(.headline)
      if let latest = report.latest {
        ForEach(AutomationPolicy.Category.allCases) { category in
          usage(category, latest.used[category.rawValue] ?? 0)
        }
        if let bytes = latest.simulatorBytes {
          LabeledContent("Simulators, never automated", value: size(bytes))
        }
      } else {
        Text("Measured at the next scheduled cleanup.").detailStyle()
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: Spacing.xSmall) {
      Text(String(localized: "\(day(report.start)) to \(day(report.end))")).detailStyle()
      Text("\(size(report.freedBytes)) freed automatically").font(.largeTitle.bold())
      Text(note).detailStyle()
    }
  }

  private var note: String {
    var parts: [String] = []
    if report.trashedBytes > 0 { let trashed = size(report.trashedBytes)
      parts.append(String(localized: "Another \(trashed) is in the Trash.")) }
    if report.skippedNights > 0 {
      parts.append(
        report.skippedNights == 1
          ? String(localized: "One night was skipped.")
          : String(localized: "\(report.skippedNights) nights were skipped.")
      )
    }
    return parts.joined(separator: " ")
  }

  private func night(_ run: AutomationRun) -> some View {
    HStack(alignment: .top) {
      Text(run.date, format: .dateTime.weekday(.wide).day())
        .frame(minWidth: 120, alignment: .leading)
      VStack(alignment: .leading, spacing: Spacing.xSmall) {
        if run.skippedForRunner {
          Label("Skipped. A runner job was in progress.", systemImage: "pause.circle")
        }
        ForEach(Array(run.removals.enumerated()), id: \.offset) { _, removal in
          HStack {
            Text(removal.name)
            Spacer()
            Label(
              removal.command ?? String(localized: "Moved to Trash"),
              systemImage: removal.command == nil ? "trash" : "terminal"
            )
              .foregroundStyle(.secondary)
            Text(size(removal.freedBytes + removal.trashedBytes)).monospacedDigit()
          }
        }
      }
    }
  }

  private func usage(_ category: AutomationPolicy.Category, _ bytes: Int64) -> some View {
    let limit = policy[category].overGB
    return HStack {
      Text(category.title).frame(width: 160, alignment: .leading)
      ProgressView(value: min(Double(bytes) / (Double(limit) * 1_000_000_000), 1))
      Text("\(size(bytes)) of \(limit) GB").monospacedDigit().frame(width: 140, alignment: .trailing)
    }
  }

  private func size(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file))
  }

  private func day(_ date: Date) -> String {
    date.formatted(.dateTime.month(.wide).day())
  }
}
