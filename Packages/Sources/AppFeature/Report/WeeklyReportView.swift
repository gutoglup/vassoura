import AutomationKit
import CleanKit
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
    /// The trash paths of the folders put back from this report.
    public var restored: Set<String> = []
    /// Why a folder could not go back, by its trash path.
    public var notes: [String: String] = [:]

    public init() {}
  }

  public enum Action: Equatable {
    case appeared
    case putBackTapped(CleanRecord)
    case putBackFinished(CleanRecord, PutBackRefusal?)
  }

  @Dependency(\.automation) var automation
  @Dependency(\.cleaner) var cleaner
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

      case let .putBackTapped(record):
        return .run { [cleaner] send in
          let refusal: PutBackRefusal?
          switch await cleaner.putBack(record) {
          case .success: refusal = nil
          case .failure(let reason): refusal = reason
          }
          await send(.putBackFinished(record, refusal))
        }

      case let .putBackFinished(record, refusal):
        let key = record.trashed?.trashPath ?? record.path
        if let refusal {
          state.notes[key] = HistoryFeature.message(for: refusal)
        } else {
          state.restored.insert(key)
          state.notes[key] = nil
        }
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
          WeeklyReportView(report: report, policy: store.policy, store: store)
            .padding(Spacing.xLarge)
        }
      }
      Divider()
      BottomBar {
        Spacer()
        SettingsLink { Text(.reportAutomationSettingsButton) }
        Button(.reportOpenHistoryButton) {
          Stores.app.send(.sectionSelected(.history))
          openWindow(id: mainWindowID)
        }
      }
    }
    .frame(minWidth: 640, minHeight: 520)
    .onAppear { store.send(.appeared) }
  }
}

struct WeeklyReportView: View {
  let report: WeeklyReport
  let policy: AutomationPolicy
  let store: StoreOf<WeeklyReportFeature>

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.large) {
      header
      Text(.reportRemovedTitle).font(.headline)
      if report.nights.isEmpty {
        Text(.reportRemovedEmpty).detailStyle()
      }
      ForEach(report.nights, id: \.date) { night($0) }
      Text(.reportUsedTitle).font(.headline)
      if let latest = report.latest {
        ForEach(AutomationPolicy.Category.allCases) { category in
          usage(category, latest.used[category.rawValue] ?? 0)
        }
        if let bytes = latest.simulatorBytes {
          LabeledContent(.reportSimulatorsLabel, value: size(bytes))
        }
      } else {
        Text(.reportUsedPending).detailStyle()
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: Spacing.xSmall) {
      Text(String(localized: .reportHeaderPeriod(start: day(report.start), end: day(report.end)))).detailStyle()
      Text(.reportHeaderFreed(size: size(report.freedBytes))).font(.largeTitle.bold())
      Text(note).detailStyle()
    }
  }

  private var note: String {
    var parts: [String] = []
    if report.trashedBytes > 0 { let trashed = size(report.trashedBytes)
      parts.append(String(localized: .reportHeaderTrashed(size: trashed))) }
    if report.skippedNights > 0 {
      parts.append(
        String(localized: .reportNightSkippedCount(count: report.skippedNights))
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
          Label(.reportNightSkippedRunner, systemImage: "pause.circle")
        }
        if run.skippedForKept == true {
          Label(.reportNightSkippedKept, systemImage: "lock.slash")
        }
        ForEach(Array(run.removals.enumerated()), id: \.offset) { _, removal in
          removalRow(removal, of: run)
        }
      }
    }
  }

  private func removalRow(_ removal: AutomationRun.Removal, of run: AutomationRun) -> some View {
    VStack(alignment: .leading, spacing: Spacing.xSmall) {
      HStack {
        Text(removal.name)
        Spacer()
        Label(
          removal.command ?? String(localized: .reportRemovedTrashed),
          systemImage: removal.command == nil ? "trash" : "terminal"
        )
          .foregroundStyle(.secondary)
        Text(size(removal.freedBytes + removal.trashedBytes)).monospacedDigit()
      }
      if let trashed = removal.trashed, let path = removal.path {
        putBack(trashed, path: path, removal, run)
      }
    }
  }

  /// Offered for what went to the Trash, with the identity the Trash gave it.
  @ViewBuilder
  private func putBack(
    _ trashed: TrashedItem, path: String, _ removal: AutomationRun.Removal, _ run: AutomationRun
  ) -> some View {
    if store.restored.contains(trashed.trashPath) {
      Label(.historyRowItemPutBack, systemImage: "arrow.uturn.backward").detailStyle()
    } else {
      HStack {
        Button(.historyPutBackButton) {
          store.send(.putBackTapped(CleanRecord(
            date: run.date, path: path, result: .movedToTrash,
            freedBytes: removal.freedBytes, trashedBytes: removal.trashedBytes, note: nil, trashed: trashed
          )))
        }
        if let note = store.notes[trashed.trashPath] {
          Text(note).detailStyle()
        }
      }
    }
  }

  private func usage(_ category: AutomationPolicy.Category, _ bytes: Int64) -> some View {
    let limit = policy[category].overGB
    return HStack {
      Text(category.title).frame(width: 160, alignment: .leading)
      ProgressView(value: min(Double(bytes) / (Double(limit) * 1_000_000_000), 1))
      Text(.reportUsedOfLimit(used: size(bytes), limit: limit))
        .monospacedDigit()
        .frame(width: 140, alignment: .trailing)
    }
  }

  private func size(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file))
  }

  private func day(_ date: Date) -> String {
    date.formatted(.dateTime.month(.wide).day())
  }
}
