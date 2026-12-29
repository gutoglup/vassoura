import CleanKit
import ComposableArchitecture
import DesignSystem
import Foundation
import LogKit
import RulesKit
import ScanKit

/// The folder tree of the last scan, loaded one level at a time.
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
    public var buildProject: BuildProject?
    public var isExpandable: Bool
    public var isExpanded: Bool
    /// Set for the short time a row takes to come or go.
    public var motion: RowMotion?
    public var isUnreadable = false
    /// Its contents couldn't be loaded, which is not the same as having none.
    public var loadFailed = false

    public var id: Path { path }
    public var name: String { path.last ?? "" }
    public var depth: Int { path.count - 1 }
  }

  /// Age from which a folder counts as old.
  public static let oldAfter: TimeInterval = 30 * 24 * 60 * 60

  /// How long a row takes to grow in or shrink out.
  public static let motionDuration = Duration.milliseconds(180)

  @ObservableState
  public struct State: Equatable {
    public var scan: IndexedScan?
    public var children: [Path: [IndexedFolder]] = [:]
    public var expanded: Set<Path> = []
    /// Whether rows take time to come and go. Off with Reduce Motion.
    public var isAnimated = false
    /// Folders just opened by hand, whose rows are still growing in.
    public var opening: Set<Path> = []
    /// Folders whose contents couldn't be loaded.
    public var loadFailed: Set<Path> = []
    /// Folders just closed by hand, whose rows stay until they have shrunk.
    public var closing: Set<Path> = []
    public var selection: Path?
    public var onlySweepable = false
    public var onlyOld = false
    /// How folders at the same level are ordered.
    public var order = Order.size
    /// What is typed in the search field.
    public var query = ""
    /// What the last search by name found. Its query may trail `query` while typing.
    public var nameSearch: NameSearch?
    /// How many matches the list leaves out, so that it stays usable.
    public var hiddenMatches = 0
    public var freeBytes: Int64?
    /// Every folder of the scan that can be swept, found anywhere in the tree.
    public var sweepable: [FoundFolder]?
    /// Folders opened by the filter or the search to show what it found. Kept apart from
    /// `expanded`, so turning the filter off restores the person's tree.
    public var revealed: Set<Path> = []
    /// What was learned about the project behind each `node_modules`.
    public var projects: [Path: NodeProject] = [:]
    /// The same, for each build folder inside a project.
    public var buildProjects: [Path: BuildProject] = [:]
    public var isInspectingProjects = false
    /// What the list shows, after expansion and filters.
    public var rows: [Row] = []
    /// The AI guess about the selected folder.
    public var guess = GuessFeature.State()
    public var removal: Removal?
    public var confirmation: Confirmation?
    /// The folder being moved to the Trash.
    public var trashing: Path?
    /// Why a confirmed folder was left where it was.
    public var trashFailure: CleanRefusal?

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
      let isLoading = revealed.contains { children[$0] == nil && !loadFailed.contains($0) }
      if !searchTerm.isEmpty, nameSearch?.query != searchTerm || isLoading { return true }
      return onlySweepable && (sweepable == nil || isInspectingProjects || isLoading)
    }

    /// The query without the spaces around it. Empty when not searching.
    public var searchTerm: String { query.trimmingCharacters(in: .whitespaces) }

    func isOpen(_ path: Path) -> Bool {
      expanded.contains(path) || ((onlySweepable || nameSearch != nil) && revealed.contains(path))
    }
  }

  public enum Action: Equatable {
    case scanChanged
    case freeSpaceLoaded(Int64?)
    case childrenLoaded(Path, [IndexedFolder])
    case childrenFailed(Path)
    case retryLoadTapped(Path)
    case sweepableFound([FoundFolder])
    case projectInspected(FoundFolder, NodeProject)
    case buildInspected(FoundFolder, BuildProject)
    case projectsInspected
    case filtersTurnedOff
    case disclosureTapped(Path)
    case animationChanged(Bool)
    case opened(Path)
    case closed(Path)
    case rowSelected(Path?)
    case onlySweepableToggled(Bool)
    case onlyOldToggled(Bool)
    case orderSelected(Order)
    case queryChanged(String)
    case nameSearched(NameSearch)
    case revealTapped(URL)
    case copyPathTapped(URL)
    /// Handled by the app, which scans again.
    case measureLibrariesTapped
    case copyCommandTapped(String)
    case guess(GuessFeature.Action)
    case removalChecked(Path, CleanRefusal?)
    case checkAgainTapped
    case trashTapped
    case trashReviewed(Path, Result<FolderReview, CleanRefusal>)
    case trashCancelled
    case trashConfirmed
    case trashFinished(Path, CleanOutcome)
    case trashFailureDismissed
    case delegate(Delegate)
  }

  @CasePathable
  public enum Delegate: Equatable {
    /// The folder at this path, from the scan root, is in the Trash now.
    case trashed(Path)
  }

  @Dependency(\.scanIndex) var scanIndex
  @Dependency(\.rules) var rules
  @Dependency(\.nodeProjects) var nodeProjects
  @Dependency(\.buildFolders) var buildFolders
  @Dependency(\.volume) var volume
  @Dependency(\.date) var date
  @Dependency(\.fileActions) var fileActions
  @Dependency(\.continuousClock) var clock
  @Dependency(\.cleaner) var cleaner

  enum CancelID { case search, nameSearch }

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
        let builds = state.buildProjects
        state.sweepable?.removeAll { builds[$0.path] != nil }
        state.projects = [:]
        state.buildProjects = [:]
        state.isInspectingProjects = true
        // What is closed now may have changed by the time it is opened again.
        let open = state.expanded.union(state.revealed)
        state.children = state.children.filter { open.contains($0.key) }
        rebuild(&state)
        return .merge(
          .send(.guess(.scanChanged(scan.finishedAt))),
          .run { [volume] send in await send(.freeSpaceLoaded(volume.freeBytes(root))) },
          // Open folders stay open: read their new contents.
          .merge(state.expanded.union(state.revealed).map(load)),
          search(root),
          searchByName(state),
          // The selected folder may have changed, or its app may have quit.
          state.removal?.status == .reviewing ? .none : checkRemoval(&state)
        )

      case let .freeSpaceLoaded(bytes):
        state.freeBytes = bytes
        return .none

      case let .childrenLoaded(path, folders):
        state.children[path] = folders
        state.loadFailed.remove(path)
        rebuild(&state)
        return state.opening.contains(path) ? settle(path, opening: true) : .none

      // Rows read before stay: they are better than nothing.
      case let .childrenFailed(path):
        state.loadFailed.insert(path)
        rebuild(&state)
        return state.opening.contains(path) ? settle(path, opening: true) : .none

      case let .retryLoadTapped(path):
        state.loadFailed.remove(path)
        rebuild(&state)
        return load(path)

      case let .sweepableFound(found):
        state.sweepable = found
        return reveal(&state)

      case let .projectInspected(folder, project):
        state.projects[folder.path] = project
        if project.verdict(now: date.now).status == .canSweep {
          state.sweepable = (state.sweepable ?? []) + [folder]
        }
        return reveal(&state)

      case let .buildInspected(folder, build):
        state.buildProjects[folder.path] = build
        if build.verdict(now: date.now).status == .canSweep {
          state.sweepable = (state.sweepable ?? []) + [folder]
        }
        return reveal(&state)

      case .projectsInspected:
        state.isInspectingProjects = false
        return .none

      case .filtersTurnedOff:
        state.onlySweepable = false
        state.onlyOld = false
        return reveal(&state)

      case let .disclosureTapped(path):
        // Tapped again while closing: it grows back from where it is.
        let wasClosing = state.closing.remove(path) != nil
        if !wasClosing, state.isOpen(path) {
          state.opening.remove(path)
          // A selection that is about to be hidden moves to the folder.
          let hidesSelection = state.selection.map { $0.count > path.count && $0.starts(with: path) } ?? false
          let select: Effect<Action> = hidesSelection ? .send(.rowSelected(path)) : .none
          guard state.isAnimated else {
            close(path, &state)
            return select
          }
          state.closing.insert(path)
          rebuild(&state)
          return .merge(select, settle(path, opening: false))
        }
        state.expanded.insert(path)
        state.loadFailed.remove(path)
        if state.isAnimated { state.opening.insert(path) }
        rebuild(&state)
        // Rows already read appear now. Others start their time when they arrive.
        let growing: Effect<Action> = state.isAnimated && state.children[path] != nil
          ? settle(path, opening: true)
          : .cancel(id: Motion(path: path))
        return .merge(growing, load(path))

      case let .animationChanged(isAnimated):
        state.isAnimated = isAnimated
        return .none

      case let .opened(path):
        state.opening.remove(path)
        rebuild(&state)
        return .none

      case let .closed(path):
        state.closing.remove(path)
        close(path, &state)
        return .none

      case let .rowSelected(path):
        state.selection = path
        return .merge(
          .send(.guess(.selected(target(path, state)))),
          checkRemoval(&state)
        )

      case .guess:
        return .none

      case .removalChecked, .checkAgainTapped, .trashTapped, .trashReviewed, .trashCancelled, .trashConfirmed,
        .trashFinished, .trashFailureDismissed, .delegate:
        return reduceRemoval(&state, action)

      case let .onlySweepableToggled(isOn):
        state.onlySweepable = isOn
        return reveal(&state)

      case let .onlyOldToggled(isOn):
        state.onlyOld = isOn
        return reveal(&state)

      case let .orderSelected(order):
        state.order = order
        return reveal(&state)

      case let .queryChanged(query):
        return changeQuery(query, &state)

      case let .nameSearched(found):
        guard found.query == state.searchTerm else { return .none }
        state.nameSearch = found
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

  private func load(_ path: Path) -> Effect<Action> {
    .run { [scanIndex] send in
      do {
        await send(.childrenLoaded(path, try await scanIndex.children(path)))
      } catch {
        ModuleLog.app.failure("The contents of a folder couldn't be loaded", error)
        await send(.childrenFailed(path))
      }
    }
  }
}

/// Looking for what can be swept.
extension FoldersFeature {
  /// With "Only sweepable" on or a name searched, opens the way to every match.
  func reveal(_ state: inout State) -> Effect<Action> {
    var wanted: Set<Path> = []
    if state.onlySweepable {
      let now = date.now
      for folder in state.sweepable ?? [] where !state.onlyOld || isOld(lastUsed(folder, state), now: now) {
        for length in 1..<max(folder.path.count, 1) {
          wanted.insert(Array(folder.path.prefix(length)))
        }
      }
    }
    wanted.formUnion(revealMatches(&state))
    state.revealed = wanted
    rebuild(&state)
    return .merge(wanted.filter { state.children[$0] == nil }.map(load))
  }

  /// For project packages only the project's activity counts.
  func lastUsed(_ folder: FoundFolder, _ state: State) -> Date? {
    if let project = state.projects[folder.path] { return project.lastActive }
    if let build = state.buildProjects[folder.path] { return build.lastActive }
    return [folder.lastModified, folder.lastAccessed].compactMap { $0 }.max()
  }

  func isOld(_ lastUsed: Date?, now: Date) -> Bool {
    lastUsed.map { now.timeIntervalSince($0) > Self.oldAfter } ?? false
  }

  /// Looks through the whole scan for what can be swept: first what the rules
  /// know, then each project that owns a `node_modules` or a build folder.
  private func search(_ root: URL) -> Effect<Action> {
    .run { [scanIndex, rules, nodeProjects, buildFolders] send in
      let found = try await scanIndex.find { path in
        let verdict = rules.verdict(Self.url(of: path, in: root))
        switch verdict.status {
        case .canSweep: return .take
        // Nothing inside a protected folder is ever offered.
        case .protected: return .skip
        case .review:
          if Self.isProjectPackages(path, verdict) { return .take }
          let isBuild = verdict.ruleID == nil && buildFolders.recognize(Self.url(of: path, in: root)) != nil
          return isBuild ? .take : .descend
        }
      }
      // What no rule speaks for was taken to look at its project.
      let packages = found.filter { rules.verdict(Self.url(of: $0.path, in: root)).status == .review }
      await send(.sweepableFound(found.filter { !packages.contains($0) }))
      // Largest first, one at a time, so results arrive where they matter.
      for folder in packages.sorted(by: { $0.totalBytes > $1.totalBytes }) {
        try Task.checkCancellation()
        let url = Self.url(of: folder.path, in: root)
        if folder.path.last == "node_modules", let project = await nodeProjects.inspect(url) {
          await send(.projectInspected(folder, project))
        } else if let build = await buildFolders.inspect(url) {
          await send(.buildInspected(folder, build))
        }
      }
      await send(.projectsInspected)
    } catch: { error, send in
      guard !(error is CancellationError) else { return }
      ModuleLog.app.failure("The search for what can be swept failed", error)
      await send(.sweepableFound([]))
      await send(.projectsInspected)
    }
    .cancellable(id: CancelID.search, cancelInFlight: true)
  }

  /// A `node_modules` that no rule speaks for.
  static func isProjectPackages(_ path: Path, _ verdict: FolderVerdict) -> Bool {
    path.last == "node_modules" && verdict.ruleID == nil
  }

  static func url(of path: Path, in root: URL) -> URL {
    path.reduce(root) { $0.appending(path: $1, directoryHint: .isDirectory) }
  }
}

/// Rows that take time to come and go.
extension FoldersFeature {
  private struct Motion: Hashable {
    let path: Path
  }

  private func close(_ path: Path, _ state: inout State) {
    state.expanded.remove(path)
    state.revealed.remove(path)
    rebuild(&state)
  }

  /// A newer tap on the same folder replaces what was waiting.
  private func settle(_ path: Path, opening: Bool) -> Effect<Action> {
    .run { [clock] send in
      try await clock.sleep(for: Self.motionDuration)
      await send(opening ? .opened(path) : .closed(path))
    }
    .cancellable(id: Motion(path: path), cancelInFlight: true)
  }

  func motion(of path: Path, _ state: State) -> RowMotion? {
    let ancestors = (1..<path.count).map { Array(path.prefix($0)) }
    if ancestors.contains(where: state.closing.contains) { return .leaving }
    return ancestors.contains(where: state.opening.contains) ? .entering : nil
  }
}
