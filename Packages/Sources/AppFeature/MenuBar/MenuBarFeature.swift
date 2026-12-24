import AutomationKit
import ComposableArchitecture
import Foundation
import ScanKit

/// The free space shown in the menu bar, and the limit it is compared with.
/// It only reads: nothing can be removed from the menu.
@Reducer
public struct MenuBarFeature {
  /// The limits offered, in GB. Zero turns the warning off.
  public static let limits = [0, 10, 20, 50]
  public static let refreshEvery = Duration.seconds(60)

  @ObservableState
  public struct State: Equatable {
    public var freeBytes: Int64?
    public var nextCleanup: Date?
    @Shared(.appStorage("lowSpaceLimitGB")) public var limitGB = 20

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
  }

  private enum CancelID { case timer }

  @Dependency(\.volume) var volume
  @Dependency(\.continuousClock) var clock
  @Dependency(\.automation) var automation
  @Dependency(\.date) var date
  @Dependency(\.calendar) var calendar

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
          .cancellable(id: CancelID.timer, cancelInFlight: true)
        )

      case .refresh:
        state.nextCleanup = automation.policy().nextRun(after: date.now, calendar: calendar)
        return .run { [volume] send in
          await send(.freeSpaceLoaded(volume.freeBytes(.homeDirectory)))
        }

      case let .freeSpaceLoaded(bytes):
        state.freeBytes = bytes
        return .none
      }
    }
  }
}
