import AlertKit
import AutomationKit
import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit

/// The free space shown in the menu bar, the limit it is compared with and the
/// alert sent when it drops below.
/// It only reads: nothing can be removed from the menu.
@Reducer
public struct MenuBarFeature {
  /// The limits offered, in GB. Zero turns the warning off.
  public static let limits = [0, 10, 20, 50]
  public static let refreshEvery = Duration.seconds(60)
  static let reportEvery: TimeInterval = 7 * 24 * 60 * 60
  /// How long "Remind Me Later" waits.
  public static let remindAfter: TimeInterval = 4 * 60 * 60
  /// Above the limit by this much, the next drop is a new one. It keeps a
  /// disk that hovers at the limit from alerting again and again.
  static let margin: Int64 = 1_000_000_000

  @ObservableState
  public struct State: Equatable {
    public var freeBytes: Int64?
    public var nextCleanup: Date?
    @Shared(.appStorage("lowSpaceLimitGB")) public var limitGB = 20
    /// The limit already alerted about, or zero. Kept, so that opening the app
    /// again doesn't repeat the alert.
    @Shared(.appStorage("lowSpaceAlertedGB")) public var alertedGB = 0
    @Shared(.appStorage("lowSpaceRemindAt")) public var remindAt = 0.0
    public var sweepableBytes: Int64?
    @Shared(.appStorage("weeklyReport")) public var isReportOn = true
    /// When the last report was announced, or zero.
    @Shared(.appStorage("weeklyReportSentAt")) public var reportSentAt = 0.0
    /// Grows each time the notification asks for the report.
    public var reportRequests = 0
    public var notificationsDenied = false
    /// Grows each time the alert asks for the window.
    public var openRequests = 0

    public init() {}

    public var isLow: Bool {
      guard let freeBytes, limitGB > 0 else { return false }
      return freeBytes < Int64(limitGB) * 1_000_000_000
    }

    /// Short, for the menu bar itself. Rounded down, so it never promises more.
    public var shortFree: String? {
      guard let freeBytes else { return nil }
      return "\(freeBytes / 1_000_000_000) GB"
    }
  }

  public enum Action: Equatable {
    /// The menu bar item appeared: keep the number current while the app runs.
    case task
    case refresh
    case freeSpaceLoaded(Int64?)
    case sweepableChanged(Int64?)
    case alertPosted(Bool)
    case alertAnswered(AlertResponse)
  }

  private enum CancelID { case timer, responses }

  @Dependency(\.volume) var volume
  @Dependency(\.continuousClock) var clock
  @Dependency(\.alerts) var alerts
  @Dependency(\.automation) var automation
  @Dependency(\.date) var date
  @Dependency(\.calendar) var calendar
  @Dependency(\.scanHistory) var scanHistory
  @Dependency(\.rules) var rules

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .task:
        return .merge(
          .send(.refresh),
          .run { [clock] send in
            for await _ in clock.timer(interval: Self.refreshEvery) {
              await send(.refresh)
            }
          }
          .cancellable(id: CancelID.timer, cancelInFlight: true),
          .run { [alerts] send in
            for await response in alerts.responses() {
              await send(.alertAnswered(response))
            }
          }
          .cancellable(id: CancelID.responses, cancelInFlight: true)
        )

      case .refresh:
        let policy = automation.policy()
        state.nextCleanup = policy.nextRun(after: date.now, calendar: calendar)
        return .merge(
          .run { [volume] send in
            await send(.freeSpaceLoaded(volume.freeBytes(HomeFolder.real)))
          },
          policy.isEnabled ? announceReport(&state) : .none
        )

      case let .freeSpaceLoaded(bytes):
        state.freeBytes = bytes
        return alertIfNeeded(&state)

      case let .sweepableChanged(bytes):
        state.sweepableBytes = bytes
        return .none

      case let .alertPosted(wasPosted):
        state.notificationsDenied = !wasPosted
        return .none

      case .alertAnswered(.open):
        state.openRequests += 1
        return .none

      case .alertAnswered(.openReport):
        state.reportRequests += 1
        return .none

      case .alertAnswered(.remindLater):
        let next = date.now.addingTimeInterval(Self.remindAfter).timeIntervalSinceReferenceDate
        state.$remindAt.withLock { $0 = next }
        state.$alertedGB.withLock { $0 = 0 }
        return .none
      }
    }
  }
  /// A week after the first run, and then once a week.
  private func announceReport(_ state: inout State) -> Effect<Action> {
    guard state.isReportOn else { return .none }
    let runs = automation.runs()
    guard let first = runs.map(\.date).min() else { return .none }
    let since = max(state.reportSentAt, first.timeIntervalSinceReferenceDate)
    guard date.now.timeIntervalSinceReferenceDate - since >= Self.reportEvery else { return .none }
    let report = WeeklyReport(runs: runs, now: date.now, calendar: calendar)
    guard !report.nights.isEmpty else { return .none }
    state.$reportSentAt.withLock { $0 = date.now.timeIntervalSinceReferenceDate }
    let freed = report.freedBytes.formatted(.byteCount(style: .file))
    let body = String(localized: .menuBarNotificationWeekFreed(size: freed))
    return .run { [alerts] _ in _ = await alerts.postReport(body) }
  }

  /// Once for each time the free space drops below the limit.
  private func alertIfNeeded(_ state: inout State) -> Effect<Action> {
    guard let free = state.freeBytes else { return .none }
    let limit = state.limitGB
    guard state.isLow else {
      if limit == 0 || free >= Int64(limit) * 1_000_000_000 + Self.margin {
        state.$alertedGB.withLock { $0 = 0 }
        state.$remindAt.withLock { $0 = 0 }
      }
      return .none
    }
    guard state.alertedGB != limit, date.now.timeIntervalSinceReferenceDate >= state.remindAt else { return .none }
    state.$alertedGB.withLock { $0 = limit }
    let alert = LowSpaceAlert(freeBytes: free, limitGB: limit, sweepableBytes: state.sweepableBytes)
    // The cause is looked up only now, so that the alert is not delayed for it.
    return .run { [alerts, scanHistory, rules, date] send in
      var named = alert
      let growth = try? await ScanGrowth.load(root: HomeFolder.real, history: scanHistory, rules: rules)
      if let change = growth?.recentCause(now: date.now), let growth {
        named.cause = LowSpaceAlert.Cause(
          folderName: change.path.last ?? "", grownBytes: change.delta, since: growth.baseline.finishedAt
        )
      }
      await send(.alertPosted(await alerts.post(named)))
    }
  }
}
