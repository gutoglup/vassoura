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
    public var project: NodeProject?
    public var isExpandable: Bool
    public var isExpanded: Bool
    public var isUnreadable = false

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
    /// What was learned about the project behind each `node_modules`.
    public var projects: [Path: NodeProject] = [:]
    public var isInspectingProjects = false
    /// What the list shows, after expansion and filters.
    public var rows: [Row] = []
    /// The AI guess about the selected folder.
    public var guess = GuessFeature.State()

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
      onlySweepable
        && (sweepable == nil || isInspectingProjects || revealed.contains { children[$0] == nil })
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
    case projectInspected(FoundFolder, NodeProject)
    case projectsInspected
    case filtersTurnedOff
    case disclosureTapped(Path)
    case rowSelected(Path?)
    case onlySweepableToggled(Bool)
    case onlyOldToggled(Bool)
    case revealTapped(URL)
    case copyPathTapped(URL)
    /// Handled by the app, which scans again.
    case measureLibrariesTapped
    case copyCommandTapped(String)
    case guess(GuessFeature.Action)
  }

  @Dependency(\.scanIndex) var scanIndex
  @Dependency(\.rules) var rules
  @Dependency(\.nodeProjects) var nodeProjects
  @Dependency(\.volume) var volume
  @Dependency(\.date) var date
  @Dependency(\.fileActions) var fileActions

  private enum CancelID { case search }

  public init() {}

  public var body: some ReducerOf<Self> {
    Scope(state: \.guess, action: \.guess) {
      GuessFeature()
    }
    Reduce { state, action in
      switch action {
      case .scanChanged:
        guard let scan = state.scan else { return .none }
        let root = scan.root
        // A project may have changed since: forget until it is read again.
        let inspected = state.projects
        state.sweepable?.removeAll { inspected[$0.path] != nil }
        state.projects = [:]
        state.isInspectingProjects = true
        rebuild(&state)
        return .merge(
          .send(.guess(.scanChanged(scan.finishedAt))),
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

      case let .projectInspected(folder, project):
        state.projects[folder.path] = project
        if project.verdict(now: date.now).status == .canSweep {
          state.sweepable = (state.sweepable ?? []) + [folder]
        }
        return reveal(&state)

      case .projectsInspected:
        state.isInspectingProjects = false
        return .none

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
        return .send(.guess(.selected(target(path, state))))

      case .guess:
        return .none

      case let .onlySweepableToggled(isOn):
        state.onlySweepable = isOn
        return reveal(&state)

      case let .onlyOldToggled(isOn):
        state.onlyOld = isOn
        return reveal(&state)

      case let .revealTapped(url):
        return .run { [fileActions] _ in await fileActions.reveal(url) }

      case .measureLibrariesTapped:
        return .none

      case let .copyPathTapped(url):
        return .run { [fileActions] _ in await fileActions.copyPath(url) }

      // Only copies: nothing here runs a command.
      case let .copyCommandTapped(command):
        return .run { [fileActions] _ in await fileActions.copyText(command) }
      }
    }
  }

  /// Only a folder that no rule knows is worth a guess.
  private func target(_ path: Path?, _ state: State) -> GuessFeature.Target? {
    guard let row = state.rows.first(where: { $0.path == path }),
      row.verdict.ruleID == nil, row.verdict.status == .review, row.project == nil,
      // What wasn't read isn't read for a guess either.
      !row.isUnreadable
    else { return nil }
    return GuessFeature.Target(path: row.path, url: row.url, sizeInBytes: row.sizeInBytes, lastUsed: row.lastUsed)
  }

  /// Looks through the whole scan for what can be swept: first what the rules
  /// know, then each project that owns a `node_modules`.
  private func search(_ root: URL) -> Effect<Action> {
    .run { [scanIndex, rules, nodeProjects] send in
      let found = try await scanIndex.find { path in
        let verdict = rules.verdict(Self.url(of: path, in: root))
        switch verdict.status {
        case .canSweep: return .take
        // Nothing inside a protected folder is ever offered.
        case .protected: return .skip
        case .review: return Self.isProjectPackages(path, verdict) ? .take : .descend
        }
      }
      let packages = found.filter { Self.isProjectPackages($0.path, rules.verdict(Self.url(of: $0.path, in: root))) }
      await send(.sweepableFound(found.filter { !packages.contains($0) }))
      // Largest first, one at a time, so results arrive where they matter.
      for folder in packages.sorted(by: { $0.totalBytes > $1.totalBytes }) {
        try Task.checkCancellation()
        if let project = await nodeProjects.inspect(Self.url(of: folder.path, in: root)) {
          await send(.projectInspected(folder, project))
        }
      }
      await send(.projectsInspected)
    } catch: { error, send in
      guard !(error is CancellationError) else { return }
      await send(.sweepableFound([]))
      await send(.projectsInspected)
    }
    .cancellable(id: CancelID.search, cancelInFlight: true)
  }

  /// A `node_modules` that no rule speaks for.
  private static func isProjectPackages(_ path: Path, _ verdict: FolderVerdict) -> Bool {
    path.last == "node_modules" && verdict.ruleID == nil
  }

  private static func url(of path: Path, in root: URL) -> URL {
    path.reduce(root) { $0.appending(path: $1, directoryHint: .isDirectory) }
  }

  /// With "Only sweepable" on, opens the way to every match.
  private func reveal(_ state: inout State) -> Effect<Action> {
    var wanted: Set<Path> = []
    if state.onlySweepable {
      let now = date.now
      for folder in state.sweepable ?? [] where !state.onlyOld || isOld(lastUsed(folder, state), now: now) {
        for length in 1..<max(folder.path.count, 1) {
          wanted.insert(Array(folder.path.prefix(length)))
        }
      }
    }
    state.revealed = wanted
    rebuild(&state)
    return .merge(wanted.filter { state.children[$0] == nil }.map(load))
  }

  /// For project packages only the project's activity counts.
  private func lastUsed(_ folder: FoundFolder, _ state: State) -> Date? {
    if let project = state.projects[folder.path] { return project.lastActive }
    return [folder.lastModified, folder.lastAccessed].compactMap { $0 }.max()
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
      var verdict = rules.verdict(folderURL)
      var lastUsed = [folder.lastModified, folder.lastAccessed].compactMap { $0 }.max()
      // The dates of installed packages say nothing about use.
      if Self.isProjectPackages(path, verdict) { lastUsed = nil }
      let project = verdict.status == .protected ? nil : state.projects[path]
      if let project {
        verdict = project.verdict(now: now)
        lastUsed = project.lastActive
      }
      let row = Row(
        path: path,
        url: folderURL,
        sizeInBytes: folder.totalBytes,
        lastUsed: lastUsed,
        verdict: verdict,
        project: project,
        isExpandable: folder.childCount > 0,
        isExpanded: isExpanded,
        isUnreadable: folder.isUnreadable
      )
      let passes = (!state.onlySweepable || row.verdict.status == .canSweep)
        && (!state.onlyOld || isOld(row.lastUsed, now: now))
      return passes || !inside.isEmpty ? [row] + inside : []
    }
  }
}
