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
    /// Every folder of the scan that can be swept, found anywhere in the tree.
    public var sweepable: [FoundFolder]?
    /// Folders opened by the filter to show what it found. Kept apart from
    /// `expanded`, so turning the filter off restores the person's tree.
    public var revealed: Set<Path> = []
    /// What the list shows, after expansion and filters.
    public var rows: [Row] = []

    public init(scan: IndexedScan? = nil) {
      self.scan = scan
    }

    /// Space in everything that can be swept. `nil` while still looking.
    public var sweepableBytes: Int64? {
      sweepable?.reduce(0) { $0 + $1.totalBytes }
    }

    public var isFiltering: Bool { onlySweepable || onlyOld }

    /// True while "Only sweepable" is still looking, or reading what it found.
    public var isSearching: Bool {
      onlySweepable && (sweepable == nil || revealed.contains { children[$0] == nil })
    }

    func isOpen(_ path: Path) -> Bool {
      expanded.contains(path) || (onlySweepable && revealed.contains(path))
    }
  }

  public enum Action: Equatable {
    case scanChanged
    case freeSpaceLoaded(Int64?)
    case childrenLoaded(Path, [IndexedFolder])
    case sweepableFound([FoundFolder])
    case filtersTurnedOff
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

  private enum CancelID { case search }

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
          .merge(state.expanded.union(state.revealed).map(load)),
          search(root)
        )

      case let .freeSpaceLoaded(bytes):
        state.freeBytes = bytes
        return .none

      case let .childrenLoaded(path, folders):
        state.children[path] = folders
        rebuild(&state)
        return .none

      case let .sweepableFound(found):
        state.sweepable = found
        return reveal(&state)

      case .filtersTurnedOff:
        state.onlySweepable = false
        state.onlyOld = false
        state.revealed = []
        rebuild(&state)
        return .none

      case let .disclosureTapped(path):
        if state.isOpen(path) {
          state.expanded.remove(path)
          state.revealed.remove(path)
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
        return reveal(&state)

      case let .onlyOldToggled(isOn):
        state.onlyOld = isOn
        return reveal(&state)

      case let .revealTapped(url):
        return .run { [fileActions] _ in await fileActions.reveal(url) }

      case let .copyPathTapped(url):
        return .run { [fileActions] _ in await fileActions.copyPath(url) }
      }
    }
  }

  /// Looks through the whole scan for what the rules say can be swept.
  private func search(_ root: URL) -> Effect<Action> {
    .run { [scanIndex, rules] send in
      let found = try await scanIndex.find { path in
        switch rules.verdict(Self.url(of: path, in: root)).status {
        case .canSweep: .take
        // Nothing inside a protected folder is ever offered.
        case .protected: .skip
        case .review: .descend
        }
      }
      await send(.sweepableFound(found))
    } catch: { _, send in
      await send(.sweepableFound([]))
    }
    .cancellable(id: CancelID.search, cancelInFlight: true)
  }

  private static func url(of path: Path, in root: URL) -> URL {
    path.reduce(root) { $0.appending(path: $1, directoryHint: .isDirectory) }
  }

  /// With "Only sweepable" on, opens the way to every match.
  private func reveal(_ state: inout State) -> Effect<Action> {
    var wanted: Set<Path> = []
    if state.onlySweepable {
      let now = date.now
      for folder in state.sweepable ?? [] where !state.onlyOld || isOld(lastUsed(folder), now: now) {
        for length in 1..<max(folder.path.count, 1) {
          wanted.insert(Array(folder.path.prefix(length)))
        }
      }
    }
    state.revealed = wanted
    rebuild(&state)
    return .merge(wanted.filter { state.children[$0] == nil }.map(load))
  }

  private func lastUsed(_ folder: FoundFolder) -> Date? {
    [folder.lastModified, folder.lastAccessed].compactMap { $0 }.max()
  }

  private func isOld(_ lastUsed: Date?, now: Date) -> Bool {
    lastUsed.map { now.timeIntervalSince($0) > Self.oldAfter } ?? false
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
      let isExpanded = state.isOpen(path)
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
      let passes = (!state.onlySweepable || row.verdict.status == .canSweep)
        && (!state.onlyOld || isOld(row.lastUsed, now: now))
      return passes || !inside.isEmpty ? [row] + inside : []
    }
  }
}
