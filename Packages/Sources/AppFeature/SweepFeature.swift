import CleanKit
import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit

/// Suggests what to clean, and cleans only what the person reviewed and
/// confirmed. Removing is CleanKit's job: nothing here touches a file.
@Reducer
public struct SweepFeature {
  public typealias Path = [String]

  /// One folder that is suggested.
  public struct Item: Equatable, Identifiable, Sendable {
    public var path: Path
    public var url: URL
    public var sizeInBytes: Int64
    public var verdict: FolderVerdict
    public var project: NodeProject?
    public var buildProject: BuildProject?

    public var id: Path { path }
    /// Set when the app can't run the command: the tool is missing, or the app is sandboxed.
    public var isCommandMissing = false
    /// The command for the person to run, when the app can't and the tool is installed.
    public var commandToCopy: String?

    /// The official command, only when it can really be run.
    public var command: OfficialCommand? { isCommandMissing ? nil : OfficialCommand.forRule(verdict.ruleID) }

    /// The person's data is only ever cleaned by the tool that owns it.
    public var methods: [CleanMethod] {
      if verdict.isUserData { return [.officialCommand] }
      return command == nil ? [.trash, .deletePermanently] : [.officialCommand, .trash, .deletePermanently]
    }

    /// The package caches and the folders that say little alone get a longer name.
    public var name: String {
      if let buildProject { return buildProject.name }
      if SweepFeature.packageCaches.contains(verdict.ruleID ?? "") { return verdict.owner ?? path.last ?? "" }
      let needsParent = ["node_modules", "_work", "_diag"].contains(path.last ?? "")
      return path.suffix(needsParent ? 2 : 1).joined(separator: "/")
    }
  }

  public struct Group: Equatable, Identifiable, Sendable {
    public var title: String
    public var subtitle: String
    public var items: [Item]

    public var id: String { "\(title)/\(subtitle)" }
    public var sizeInBytes: Int64 { items.reduce(0) { $0 + $1.sizeInBytes } }
  }

  /// An item and how it is to be removed, fixed at the moment of the review.
  public struct Planned: Equatable, Identifiable, Sendable {
    public var item: Item
    public var method: CleanMethod

    public var id: Path { item.path }
    var cleanItem: CleanItem {
      CleanItem(folder: item.url, method: method, offeredAs: item.verdict.status)
    }
  }

  public struct Report: Equatable, Identifiable, Sendable {
    public var planned: Planned
    public var outcome: CleanOutcome

    public var id: Path { planned.id }
  }

  public struct Run: Equatable, Sendable {
    /// What this run cleans, in order.
    public var batch: [Planned]
    public var done = 0
    /// Everything attempted so far, including runs before a "Try Again".
    public var reports: [Report] = []
    public var isStopping = false
    /// When the current item started, to show for how long it has been at work.
    public var currentStarted = Date.distantPast
    /// Set once Undo has run. `undoNotes` says why each item could not go back.
    public var undone = false
    public var undoNotes: [String] = []

    public var current: Planned? { done < batch.count ? batch[done] : nil }
    public var cleaned: [Report] { reports.filter { $0.outcome.refusal == nil } }
    public var failed: [Report] { reports.filter { $0.outcome.refusal != nil } }
    /// Left alone because the person pressed Stop.
    public var notStarted: Int { batch.count - done }
    public var freedBytes: Int64 { reports.reduce(0) { $0 + $1.outcome.freedBytes } }
    public var trashedBytes: Int64 { reports.reduce(0) { $0 + $1.outcome.trashedBytes } }
  }

  public enum Phase: Equatable, Sendable {
    case list
    case simulation
    case cleaning(Run)
    case result(Run)
  }

  @ObservableState
  public struct State: Equatable {
    public var scan: IndexedScan?
    public var items: [Item] = []
    /// The person's data that only its own command may clean, when the app can't
    /// run it. Never selected and never cleaned: it is here to show the command.
    public var commandOnly: [Item] = []
    public var isSearching = false
    /// Checkboxes the person changed. Without one, only "Can sweep" is selected.
    public var choices: [Path: Bool] = [:]
    public var chosenMethods: [Path: CleanMethod] = [:]
    /// Items whose owner app is running, with its name.
    public var blocked: [Path: String] = [:]
    public var freeBytes: Int64?
    public var phase = Phase.list
    /// What the final review shows. Only this is cleaned when confirmed.
    public var review: [Planned]?
    /// The suggestion the person just kept, until Undo or the next action.
    public var justKept: Item?
    /// Folders the person kept for good, shown at the end of the list.
    public var keptCount = 0
    var searchedScan: Date?

    public init(scan: IndexedScan? = nil) {
      self.scan = scan
    }

    public func isSelected(_ item: Item) -> Bool {
      blocked[item.path] == nil && (choices[item.path] ?? (item.verdict.status == .canSweep))
    }

    /// Drops what was suggested inside a folder moved to the Trash from another
    /// screen. A suggestion that contained it stays: the refresh updates its size.
    mutating func forget(_ folder: Path) {
      let isStale = { (path: Path) in path.starts(with: folder) }
      items.removeAll { isStale($0.path) }
      commandOnly.removeAll { isStale($0.path) }
      choices = choices.filter { !isStale($0.key) }
      chosenMethods = chosenMethods.filter { !isStale($0.key) }
      blocked = blocked.filter { !isStale($0.key) }
      review?.removeAll { isStale($0.id) }
      if review?.isEmpty == true { review = nil }
    }

    public func method(of item: Item) -> CleanMethod {
      chosenMethods[item.path] ?? item.methods[0]
    }

    /// Largest first, groups and items alike.
    public var groups: [Group] {
      Dictionary(grouping: items, by: SweepFeature.groupName)
        .map { name, items in
          Group(title: name.title, subtitle: name.subtitle, items: items.sorted(by: SweepFeature.larger))
        }
        .sorted { ($0.sizeInBytes, $1.id) > ($1.sizeInBytes, $0.id) }
    }

    public var selected: [Planned] {
      groups.flatMap(\.items).filter(isSelected).map { Planned(item: $0, method: method(of: $0)) }
    }
  }

  public enum Action: Equatable {
    case scanChanged
    /// The screen came into view: apps may have been opened or closed.
    case appeared
    case freeSpaceLoaded(Int64?)
    case found([Item])
    case commandOnlyFound([Item])
    case copyCommandTapped(String)
    case projectFound(Item)
    case searchFinished
    case blockedChecked(checked: [Path], blocked: [Path: String])
    case itemToggled(Path, Bool)
    case groupToggled(String, Bool)
    case methodChosen(Path, CleanMethod)
    case retryBlockedTapped(Path)
    /// "Never suggest this folder": the folder is kept, and leaves the list.
    case keepTapped(Path)
    case undoKeepTapped
    case simulateTapped
    case backToListTapped
    case reviewTapped
    case reviewCancelled
    case confirmTapped
    case stopTapped
    case itemCleaned(CleanOutcome)
    case retryTapped(Path)
    case doneTapped
    case openTrashTapped
    case undoTapped
    case undoFinished([String])
    case delegate(Delegate)
  }

  @CasePathable
  public enum Delegate: Equatable {
    /// Something was removed, so the last scan is out of date in `folders`, and
    /// in the Trash when something was moved there.
    case cleaned(folders: [Path], movedToTrash: Bool)
  }

  static let packageCaches: Set<String> = [
    "npm.cache", "pnpm.store", "yarn.cache", "cocoapods.cache", "homebrew.cache",
  ]

  @Dependency(\.cleaner) var cleaner
  @Dependency(\.volume) var volume
  @Dependency(\.date) var date
  @Dependency(\.fileActions) var fileActions
  @Dependency(\.keptFolders) var keptFolders

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      // The app searches the scan, for this screen and for Folders.
      case .scanChanged:
        return state.scan.map { loadFreeSpace($0.root) } ?? .none

      case .appeared:
        return .merge(
          state.scan.map { loadFreeSpace($0.root) } ?? .none,
          checkBlocked(state.items)
        )

      case let .freeSpaceLoaded(bytes):
        state.freeBytes = bytes
        return .none

      case let .found(items):
        state.items = visible(items)
        state.keptCount = keptTotal()
        return .none

      case let .commandOnlyFound(items):
        state.commandOnly = items.sorted(by: SweepFeature.larger)
        return .none

      case let .copyCommandTapped(command):
        return .run { [fileActions] _ in await fileActions.copyText(command) }

      case let .projectFound(item):
        state.items.removeAll { $0.path == item.path }
        state.items += visible([item])
        return .none

      case .searchFinished:
        state.isSearching = false
        return .none

      case let .blockedChecked(checked, blocked):
        for path in checked { state.blocked[path] = blocked[path] }
        return .none

      case let .itemToggled(path, isOn):
        state.choices[path] = isOn
        return .none

      case let .groupToggled(id, isOn):
        for item in state.groups.first(where: { $0.id == id })?.items ?? [] where state.blocked[item.path] == nil {
          state.choices[item.path] = isOn
        }
        return .none

      case let .methodChosen(path, method):
        guard state.items.first(where: { $0.path == path })?.methods.contains(method) == true else { return .none }
        state.chosenMethods[path] = method
        return .none

      case let .keepTapped(path):
        guard let item = state.items.first(where: { $0.path == path }) else { return .none }
        // Nothing leaves the list unless the list was written.
        do { try keptFolders.keep(item.url) } catch { return .none }
        state.forget(path)
        state.justKept = item
        state.keptCount = keptTotal()
        return .none

      case .undoKeepTapped:
        guard let item = state.justKept else { return .none }
        state.justKept = nil
        do { try keptFolders.stopKeeping(item.url) } catch { return .none }
        state.keptCount = keptTotal()
        state.items.append(item)
        return checkBlocked([item])

      case let .retryBlockedTapped(path):
        return checkBlocked(state.items.filter { $0.path == path })

      case .simulateTapped:
        guard state.phase == .list, !state.selected.isEmpty else { return .none }
        state.phase = .simulation
        return .none

      case .backToListTapped, .doneTapped:
        if case .cleaning = state.phase { return .none }
        state.phase = .list
        return .none

      case .reviewTapped:
        guard state.phase == .list || state.phase == .simulation, !state.selected.isEmpty else { return .none }
        state.review = state.selected
        return .none

      case .reviewCancelled:
        state.review = nil
        return .none

      case .confirmTapped:
        guard let batch = state.review else { return .none }
        state.review = nil
        return start(Run(batch: batch), &state)

      case .stopTapped:
        guard case var .cleaning(run) = state.phase else { return .none }
        run.isStopping = true
        state.phase = .cleaning(run)
        // A command can hang for minutes, so Stop ends it. Anything else finishes.
        guard run.current?.method == .officialCommand else { return .none }
        return .run { [cleaner] _ in cleaner.stopCommand() }

      case let .itemCleaned(outcome):
        return finish(outcome, &state)

      case let .retryTapped(path):
        guard case let .result(previous) = state.phase,
          let report = previous.failed.first(where: { $0.id == path })
        else { return .none }
        var run = Run(batch: [report.planned])
        run.reports = previous.reports.filter { $0.id != path }
        return start(run, &state)

      case .openTrashTapped:
        return .run { [fileActions] _ in await fileActions.openTrash() }

      case .undoTapped:
        guard case .result(let run) = state.phase else { return .none }
        let moved = run.cleaned.compactMap { report -> CleanRecord? in
          guard let trashed = report.outcome.trashed else { return nil }
          return CleanRecord(
            date: Date(), path: report.planned.item.url.path(percentEncoded: false), result: .movedToTrash,
            freedBytes: 0, trashedBytes: report.outcome.trashedBytes, note: nil, trashed: trashed)
        }
        return .run { [cleaner] send in
          var notes: [String] = []
          for record in moved {
            if case .failure(let refusal) = await cleaner.putBack(record) {
              notes.append("\(URL(filePath: record.path).lastPathComponent): \(HistoryFeature.message(for: refusal))")
            }
          }
          await send(.undoFinished(notes))
        }

      case let .undoFinished(notes):
        guard case .result(var run) = state.phase else { return .none }
        run.undone = true
        run.undoNotes = notes
        state.phase = .result(run)
        return .none

      case .delegate:
        return .none
      }
    }
  }

  // MARK: Cleaning

  private func start(_ run: Run, _ state: inout State) -> Effect<Action> {
    var run = run
    run.currentStarted = date.now
    state.phase = .cleaning(run)
    return run.current.map(clean) ?? .none
  }

  /// One item at a time, so that Stop starts no other and the current one reports.
  private func clean(_ planned: Planned) -> Effect<Action> {
    .run { [cleaner] send in
      for await outcome in cleaner.clean([planned.cleanItem]) {
        await send(.itemCleaned(outcome))
      }
    }
  }

  private func finish(_ outcome: CleanOutcome, _ state: inout State) -> Effect<Action> {
    guard case var .cleaning(run) = state.phase, let planned = run.current else { return .none }
    run.reports.append(Report(planned: planned, outcome: outcome))
    run.done += 1
    if outcome.refusal == nil {
      state.items.removeAll { $0.path == planned.id }
      state.choices[planned.id] = nil
      state.chosenMethods[planned.id] = nil
    }
    if !run.isStopping, let next = run.current {
      run.currentStarted = date.now
      state.phase = .cleaning(run)
      return clean(next)
    }
    state.phase = .result(run)
    guard !run.cleaned.isEmpty else { return .none }
    // What failed may have been removed in part, so it is read again too.
    let movedToTrash = run.cleaned.contains { $0.planned.method == .trash }
    return .send(.delegate(.cleaned(folders: run.reports.map(\.id), movedToTrash: movedToTrash)))
  }
}
