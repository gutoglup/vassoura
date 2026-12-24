import ComposableArchitecture
import DiskAccessKit
import Foundation
import ScanKit

/// The root of the app: one window with Folders, Sweep and History, and the
/// Full Disk Access check that decides between full and limited mode.
@Reducer
public struct AppFeature {
  @ObservableState
  public struct State: Equatable {
    public var section: Section
    public var diskAccess: DiskAccessStatus
    public var folders = FoldersFeature.State()
    public var sweep = SweepFeature.State()
    public var history = HistoryFeature.State()
    /// The last finished scan, from the index or from this run.
    public var lastScan: IndexedScan? {
      get { folders.scan }
      set {
        folders.scan = newValue
        sweep.scan = newValue
      }
    }
    public var hasLoadedIndex = false
    public var isScanning = false
    public var progress: ScanProgress?
    public var scanFailed = false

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
    case indexLoaded(IndexedScan?)
    case scanButtonTapped
    case scanProgressed(ScanProgress)
    case scanSaved(IndexedScan?)
    case scanFailed
    case folders(FoldersFeature.Action)
    case sweep(SweepFeature.Action)
    case history(HistoryFeature.Action)
  }

  private enum CancelID { case scan }

  @Dependency(\.diskAccess) var diskAccess
  @Dependency(\.scanClient) var scanClient
  @Dependency(\.scanIndex) var scanIndex
  @Dependency(\.date) var date
  @Dependency(\.scanHistory) var scanHistory

  public init() {}

  public var body: some ReducerOf<Self> {
    Scope(state: \.folders, action: \.folders) {
      FoldersFeature()
    }
    Scope(state: \.sweep, action: \.sweep) {
      SweepFeature()
    }
    Scope(state: \.history, action: \.history) {
      HistoryFeature()
    }
    Reduce { state, action in
      switch action {
      case .onAppear:
        guard !state.hasLoadedIndex else { return .none }
        state.hasLoadedIndex = true
        return .run { [diskAccess, scanIndex] send in
          await send(.diskAccessChecked(diskAccess.status()))
          // An index that can't be read is the same as no index: scan again.
          await send(.indexLoaded((try? await scanIndex.load()) ?? nil))
        }

      case .becameActive:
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

      case let .indexLoaded(scan):
        state.lastScan = scan
        // Refresh in the background. The first scan waits for the person to
        // ask, so macOS doesn't prompt for folders as soon as the app opens.
        return scan == nil ? .none : startScan(&state)

      case .scanButtonTapped:
        return startScan(&state)

      case let .scanProgressed(progress):
        state.progress = progress
        return .none

      case let .scanSaved(scan):
        state.lastScan = scan
        state.isScanning = false
        state.progress = nil
        return refreshHistory(state)

      case .scanFailed:
        state.scanFailed = true
        state.isScanning = false
        state.progress = nil
        return .none

      case .sweep(.delegate(.cleaned)):
        // A scan already running may have read what is gone now: start over.
        state.isScanning = false
        return startScan(&state)

      case .sweep(.searchFinished):
        return recordSweepable(state)

      case .history(.delegate(.scanRequested)):
        state.section = .folders
        return startScan(&state)

      case .folders, .sweep, .history:
        return .none
      }
    }
  }

  private func refreshHistory(_ state: State) -> Effect<Action> {
    state.section == .history ? .send(.history(.appeared)) : .none
  }

  /// The history shows what could be swept after each scan.
  private func recordSweepable(_ state: State) -> Effect<Action> {
    guard let scan = state.sweep.scan else { return .none }
    let bytes = state.sweep.items.filter { $0.verdict.status == .canSweep }.reduce(0) { $0 + $1.sizeInBytes }
    return .run { [scanHistory] _ in
      try? await scanHistory.setSweepable(bytes, scan.finishedAt)
    }
  }

  private func startScan(_ state: inout State) -> Effect<Action> {
    guard !state.isScanning else { return .none }
    state.isScanning = true
    state.scanFailed = false
    let request = ScanRequest(root: state.lastScan?.root ?? .homeDirectory)
    return .run { [scanClient, scanIndex, scanHistory, date] send in
      for try await event in scanClient.scan(request) {
        switch event {
        case .progress(let progress):
          await send(.scanProgressed(progress))
        case .finished(let result):
          let finishedAt = date.now
          try await scanIndex.save(result, finishedAt)
          // A history that can't be written doesn't fail the scan.
          try? await scanHistory.record(result, finishedAt)
          await send(.scanSaved(try await scanIndex.load()))
        }
      }
    } catch: { _, send in
      await send(.scanFailed)
    }
    .cancellable(id: CancelID.scan, cancelInFlight: true)
  }
}
