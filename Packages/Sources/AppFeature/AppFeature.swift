import ComposableArchitecture
import DiskAccessKit

/// The root of the app: one window with Folders, Sweep and History, and the
/// Full Disk Access check that decides between full and limited mode.
@Reducer
public struct AppFeature {
  @ObservableState
  public struct State: Equatable {
    public var section: Section
    public var diskAccess: DiskAccessStatus

    public init(section: Section = .folders, diskAccess: DiskAccessStatus = .unknown) {
      self.section = section
      self.diskAccess = diskAccess
    }

    /// True when the app should explain that some folders can't be read.
    public var isLimitedMode: Bool { diskAccess == .limited }
  }

  public enum Section: String, CaseIterable, Identifiable, Sendable {
    case folders
    case sweep
    case history

    public var id: Self { self }

    public var title: String {
      switch self {
      case .folders: "Folders"
      case .sweep: "Sweep"
      case .history: "History"
      }
    }
  }

  public enum Action: Equatable {
    case onAppear
    /// The window came back to the front, for example after the person
    /// changed Full Disk Access in System Settings.
    case becameActive
    case diskAccessChecked(DiskAccessStatus)
    case openDiskAccessSettingsTapped
    case sectionSelected(Section)
  }

  @Dependency(\.diskAccess) var diskAccess

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .onAppear, .becameActive:
        return .run { [diskAccess] send in
          await send(.diskAccessChecked(diskAccess.status()))
        }

      case let .diskAccessChecked(status):
        state.diskAccess = status
        return .none

      case .openDiskAccessSettingsTapped:
        return .run { [diskAccess] _ in
          await diskAccess.openSettings()
        }

      case let .sectionSelected(section):
        state.section = section
        return .none
      }
    }
  }
}
