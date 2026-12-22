import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit

/// The folder tree of the last scan, largest first, loaded one level at a time.
@Reducer
public struct FoldersFeature {
  /// Folder names from the scan root. Stable across rescans, unlike index ids.
  public typealias Path = [String]

  public struct Row: Equatable, Identifiable, Sendable {
    public var path: Path
    public var url: URL
    public var sizeInBytes: Int64
    public var lastUsed: Date?
    public var verdict: FolderVerdict
    public var isExpandable: Bool
    public var isExpanded: Bool

    public var id: Path { path }
    public var name: String { path.last ?? "" }
    public var depth: Int { path.count - 1 }
  }

  /// Age from which a folder counts as old.
  public static let oldAfter: TimeInterval = 30 * 24 * 60 * 60

  @ObservableState
  public struct State: Equatable {
    public var scan: IndexedScan?
    public var children: [Path: [IndexedFolder]] = [:]
    public var expanded: Set<Path> = []
    public var selection: Path?
    public var onlySweepable = false
    public var onlyOld = false
    public var freeBytes: Int64?
    /// What the list shows, after expansion and filters.
    public var rows: [Row] = []

    public init(scan: IndexedScan? = nil) {
      self.scan = scan
    }
  }

  public enum Action: Equatable {
    case scanChanged
    case freeSpaceLoaded(Int64?)
    case childrenLoaded(Path, [IndexedFolder])
    case disclosureTapped(Path)
    case rowSelected(Path?)
    case onlySweepableToggled(Bool)
    case onlyOldToggled(Bool)
    case revealTapped(URL)
    case copyPathTapped(URL)
  }

  @Dependency(\.scanIndex) var scanIndex
  @Dependency(\.rules) var rules
  @Dependency(\.volume) var volume
  @Dependency(\.date) var date
  @Dependency(\.fileActions) var fileActions

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .scanChanged:
        guard let root = state.scan?.root else { return .none }
        rebuild(&state)
        return .merge(
          .run { [volume] send in await send(.freeSpaceLoaded(volume.freeBytes(root))) },
          // Open folders stay open: read their new contents.
          .merge(state.expanded.map(load))
        )

      case let .freeSpaceLoaded(bytes):
        state.freeBytes = bytes
        return .none

      case let .childrenLoaded(path, folders):
        state.children[path] = folders
        rebuild(&state)
        return .none

      case let .disclosureTapped(path):
        if state.expanded.remove(path) != nil {
          rebuild(&state)
          return .none
        }
        state.expanded.insert(path)
        rebuild(&state)
        return load(path)

      case let .rowSelected(path):
        state.selection = path
        return .none

      case let .onlySweepableToggled(isOn):
        state.onlySweepable = isOn
        rebuild(&state)
        return .none

      case let .onlyOldToggled(isOn):
        state.onlyOld = isOn
        rebuild(&state)
        return .none

      case let .revealTapped(url):
        return .run { [fileActions] _ in await fileActions.reveal(url) }

      case let .copyPathTapped(url):
        return .run { [fileActions] _ in await fileActions.copyPath(url) }
      }
    }
  }

  private func load(_ path: Path) -> Effect<Action> {
    .run { [scanIndex] send in
      await send(.childrenLoaded(path, (try? await scanIndex.children(path)) ?? []))
    }
  }

  private func rebuild(_ state: inout State) {
    guard let scan = state.scan else {
      state.rows = []
      return
    }
    state.rows = rows(of: scan.folders, under: [], at: scan.root, state: state, now: date.now)
  }

  /// Depth first. A filtered-out folder still shows when something open
  /// inside it passes, so the match keeps its place in the tree.
  private func rows(
    of folders: [IndexedFolder], under parent: Path, at url: URL, state: State, now: Date
  ) -> [Row] {
    folders.flatMap { folder -> [Row] in
      let path = parent + [folder.name]
      let folderURL = url.appending(path: folder.name, directoryHint: .isDirectory)
      let isExpanded = state.expanded.contains(path)
      let inside = isExpanded
        ? rows(of: state.children[path] ?? [], under: path, at: folderURL, state: state, now: now)
        : []
      let row = Row(
        path: path,
        url: folderURL,
        sizeInBytes: folder.totalBytes,
        lastUsed: [folder.lastModified, folder.lastAccessed].compactMap { $0 }.max(),
        verdict: rules.verdict(folderURL),
        isExpandable: folder.childCount > 0,
        isExpanded: isExpanded
      )
      let isOld = row.lastUsed.map { now.timeIntervalSince($0) > Self.oldAfter } ?? false
      let passes = (!state.onlySweepable || row.verdict.status == .canSweep) && (!state.onlyOld || isOld)
      return passes || !inside.isEmpty ? [row] + inside : []
    }
  }
}
