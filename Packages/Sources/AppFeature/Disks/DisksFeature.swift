import ComposableArchitecture
import Foundation
import LogKit
import ScanKit

/// A folder of a scanned disk, with its largest subfolders.
public struct DiskFolder: Equatable, Identifiable, Sendable {
  /// Levels and folders per level that are listed: a disk can hold millions.
  static let depth = 4
  static let breadth = 30

  public var url: URL
  public var bytes: Int64
  /// `nil` when there is nothing to open.
  public var children: [DiskFolder]?

  public var id: URL { url }

  init(url: URL, bytes: Int64, children: [DiskFolder]? = nil) {
    self.url = url
    self.bytes = bytes
    self.children = children
  }

  static func largest(of result: ScanResult) -> [DiskFolder] {
    let nodes = Dictionary(uniqueKeysWithValues: result.folders.map { ($0.id, $0) })
    func list(_ ids: [FolderNode.ID], level: Int) -> [DiskFolder]? {
      guard level <= depth else { return nil }
      let folders = ids.compactMap { nodes[$0] }.sorted { $0.totalBytes > $1.totalBytes }.prefix(breadth)
      guard !folders.isEmpty else { return nil }
      return folders.map {
        DiskFolder(url: result.url(of: $0.id), bytes: $0.totalBytes, children: list($0.childIDs, level: level + 1))
      }
    }
    return list(result.rootNode?.childIDs ?? [], level: 1) ?? []
  }
}

/// The disks connected besides the startup one. It only reads: nothing here can
/// be removed, and the scan the rest of the app works on is left alone.
@Reducer
public struct DisksFeature {
  public struct Listing: Equatable, Sendable {
    public var totalBytes: Int64
    public var unreadableCount: Int
    public var folders: [DiskFolder]
  }

  @ObservableState
  public struct State: Equatable {
    public var volumes: [Volume] = []
    public var selected: URL?
    public var isScanning = false
    public var progress: ScanProgress?
    public var listing: Listing?
    public var failed = false

    public init() {}
  }

  public enum Action: Equatable {
    case refresh
    case volumeSelected(URL?)
    case cancelTapped
    case scanProgressed(ScanProgress)
    case scanFinished(Listing)
    case scanFailed
    case showInFinderTapped(URL)
  }

  private enum CancelID { case scan }

  @Dependency(\.volume) var volume
  @Dependency(\.scanClient) var scanClient
  @Dependency(\.fileActions) var fileActions

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .refresh:
        state.volumes = volume.volumes()
        // A disk that was ejected takes its list with it.
        if let selected = state.selected, !state.volumes.contains(where: { $0.url == selected }) {
          clear(&state)
          state.selected = nil
          return .cancel(id: CancelID.scan)
        }
        return .none

      case let .volumeSelected(url):
        guard url != state.selected || state.listing == nil, !state.isScanning || url != state.selected
        else { return .none }
        clear(&state)
        state.selected = url
        guard let url else { return .cancel(id: CancelID.scan) }
        state.isScanning = true
        return scan(url)

      case .cancelTapped:
        clear(&state)
        state.selected = nil
        return .cancel(id: CancelID.scan)

      case let .scanProgressed(progress):
        state.progress = progress
        return .none

      case let .scanFinished(listing):
        state.isScanning = false
        state.progress = nil
        state.listing = listing
        return .none

      case .scanFailed:
        state.isScanning = false
        state.progress = nil
        state.failed = true
        return .none

      case let .showInFinderTapped(url):
        return .run { [fileActions] _ in await fileActions.reveal(url) }
      }
    }
  }

  private func clear(_ state: inout State) {
    state.isScanning = false
    state.progress = nil
    state.listing = nil
    state.failed = false
  }

  private func scan(_ root: URL) -> Effect<Action> {
    .run { [scanClient] send in
      for try await event in scanClient.scan(ScanRequest(root: root)) {
        switch event {
        case let .progress(progress):
          await send(.scanProgressed(progress))
        case let .finished(result):
          await send(.scanFinished(Listing(
            totalBytes: result.totalBytes, unreadableCount: result.unreadable.count,
            folders: DiskFolder.largest(of: result)
          )))
        }
      }
    } catch: { error, send in
      ModuleLog.app.failure("The disk scan failed", error)
      await send(.scanFailed)
    }
    .cancellable(id: CancelID.scan, cancelInFlight: true)
  }
}
