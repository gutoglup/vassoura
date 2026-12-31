import CleanKit
import ComposableArchitecture
import Foundation
import LogKit
import RulesKit
import ScanKit

/// What happened before: past scans and cleanups, what grew between two
/// scans, and the report. It only reads.
@Reducer
public struct HistoryFeature {
  @ObservableState
  public struct State: Equatable {
    public var items: [CleanedItem] = []
    public var scans: [ScanSnapshot] = []
    public var entries: [HistoryEntry] = []
    public var isLoaded = false
    /// The history exists but can't be read.
    public var readFailed = false
    public var expanded: Set<String> = []
    /// What changed in each expanded scan since the one before it.
    public var changes: [String: ScanComparison] = [:]
    public var compare: Compare?
    public var export: Export?
    /// Why an item could not be put back, by its original path.
    public var putBackNotes: [String: String] = [:]

    public init() {}

    /// Comparing needs two scans of the same folder.
    public var canCompare: Bool { scans.contains { scans.previous(to: $0) != nil } }
  }

  public struct Compare: Equatable, Sendable {
    public var from: ScanSnapshot
    public var to: ScanSnapshot
    public var comparison: ScanComparison?
  }

  public struct Export: Equatable, Sendable {
    var options = HistoryReport.Options()
    var compared: ReportComparison?
    var date: Date
    public var text = ""
    public var isSaving = false
  }

  public enum Action: Equatable {
    case appeared
    case loaded([CleanedItem], [ScanSnapshot], failed: Bool)
    case rowToggled(String)
    case changesLoaded(String, ScanComparison)
    case compareTapped
    case fromSelected(Int64)
    case toSelected(Int64)
    case compared(Int64, Int64, ScanComparison)
    case backTapped
    case exportTapped
    case exportCompared(ReportComparison)
    case cleanupsIncluded(Bool)
    case scansIncluded(Bool)
    case comparisonIncluded(Bool)
    case exportConfirmed
    case savingDismissed
    case exportSaved
    case exportCancelled
    case scanTapped
    case putBackTapped(CleanRecord)
    case putBackFinished(CleanRecord, PutBackRefusal?)
    /// Every item of one cleanup that is still in the Trash.
    case putBackAll([CleanRecord])
    case delegate(Delegate)
  }

  @CasePathable
  public enum Delegate: Equatable {
    case scanRequested
    /// Items were put back, so the last scan is out of date at `paths` (full paths).
    case restored(paths: [String])
  }

  @Dependency(\.cleaner) var cleaner
  @Dependency(\.scanHistory) var scanHistory
  @Dependency(\.rules) var rules
  @Dependency(\.date) var date
  @Dependency(\.homeFolder) var homeFolder

  private enum CancelID { case load, compare }

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .appeared:
        return load()

      case let .loaded(items, scans, failed):
        state.items = items
        state.scans = scans
        state.entries = HistoryEntry.timeline(items: items, scans: scans)
        state.isLoaded = true
        state.readFailed = failed
        return .none

      case let .rowToggled(id):
        return toggle(id, &state)

      case let .changesLoaded(id, comparison):
        state.changes[id] = comparison
        return .none

      case .compareTapped:
        guard let to = state.scans.first(where: { state.scans.previous(to: $0) != nil }),
          let from = state.scans.previous(to: to)
        else { return .none }
        state.compare = Compare(from: from, to: to)
        return compare(from, to)

      case let .fromSelected(id):
        return select(id, as: \.from, &state)

      case let .toSelected(id):
        return select(id, as: \.to, &state)

      case let .compared(from, to, comparison):
        guard state.compare?.from.id == from, state.compare?.to.id == to else { return .none }
        state.compare?.comparison = comparison
        return .none

      case .backTapped:
        state.compare = nil
        return .none

      case .scanTapped:
        return .send(.delegate(.scanRequested))

      case let .putBackTapped(record):
        return .run { [cleaner] send in
          let refusal: PutBackRefusal?
          switch await cleaner.putBack(record) {
          case .success: refusal = nil
          case .failure(let reason): refusal = reason
          }
          await send(.putBackFinished(record, refusal))
        }

      case let .putBackAll(records):
        return .merge(records.map { .send(.putBackTapped($0)) })

      case let .putBackFinished(record, refusal):
        guard let refusal else {
          state.putBackNotes[record.path] = nil
          return .merge(load(), .send(.delegate(.restored(paths: [record.path]))))
        }
        state.putBackNotes[record.path] = Self.message(for: refusal)
        return .none

      case .delegate:
        return .none

      default:
        return export(action, &state)
      }
    }
  }

  /// What the person is told when an item can't go back.
  static func message(for refusal: PutBackRefusal) -> String {
    switch refusal {
    case .notRecorded: String(localized: .historyPutBackRefusalNotRecorded)
    case .trashEmptied: String(localized: .historyPutBackRefusalTrashEmptied)
    case .changedInTrash: String(localized: .historyPutBackRefusalChangedInTrash)
    case .placeTaken: String(localized: .historyPutBackRefusalPlaceTaken)
    case .parentMissing: String(localized: .historyPutBackRefusalParentMissing)
    case .throughLink: String(localized: .historyPutBackRefusalThroughLink)
    case .failed: String(localized: .historyPutBackRefusalFailed)
    }
  }

  private func load() -> Effect<Action> {
    .run { [cleaner, scanHistory, rules, homeFolder] send in
      var failed = false
      var records: [CleanRecord] = []
      var scans: [ScanSnapshot] = []
      do {
        records = try await cleaner.history()
      } catch {
        ModuleLog.app.failure("The cleanup history couldn't be read", error)
        failed = true
      }
      do {
        scans = try await scanHistory.snapshots()
      } catch {
        ModuleLog.app.failure("The scan history couldn't be read", error)
        failed = true
      }
      let home = homeFolder()
      // A put-back line written after the removal means it is no longer to put back.
      let restored = records.filter { $0.result == .putBack }
      let items = records.map { record in
        CleanedItem(
          record, verdict: rules.verdict(URL(filePath: record.path, directoryHint: .isDirectory)), home: home,
          putBackDone: restored.contains { $0.path == record.path && $0.date >= record.date }
        )
      }
      await send(.loaded(items, scans, failed: failed))
    }
    .cancellable(id: CancelID.load, cancelInFlight: true)
  }

  private func toggle(_ id: String, _ state: inout State) -> Effect<Action> {
    if state.expanded.remove(id) != nil { return .none }
    state.expanded.insert(id)
    guard state.changes[id] == nil,
      case let .scan(scan, previous?) = state.entries.first(where: { $0.id == id })?.kind
    else { return .none }
    return .run { [scanHistory, rules] send in
      await send(.changesLoaded(id, try await Self.comparison(previous, scan, scanHistory, rules)))
    } catch: { error, _ in
      ModuleLog.app.failure("The changes of a scan couldn't be read", error)
    }
  }

  private func select(
    _ id: Int64, as side: WritableKeyPath<Compare, ScanSnapshot>, _ state: inout State
  ) -> Effect<Action> {
    guard var compare = state.compare, let scan = state.scans.first(where: { $0.id == id }) else { return .none }
    compare[keyPath: side] = scan
    // Two different folders can't be compared: the other side follows.
    if compare.from.root != compare.to.root {
      let other: WritableKeyPath<Compare, ScanSnapshot> = side == \.from ? \.to : \.from
      if let same = state.scans.first(where: { $0.root == scan.root && $0.id != scan.id }) {
        compare[keyPath: other] = same
      } else {
        compare[keyPath: other] = scan
      }
    }
    if compare.from.finishedAt > compare.to.finishedAt {
      (compare.from, compare.to) = (compare.to, compare.from)
    }
    compare.comparison = nil
    state.compare = compare
    return self.compare(compare.from, compare.to)
  }

  private func compare(_ from: ScanSnapshot, _ to: ScanSnapshot) -> Effect<Action> {
    .run { [scanHistory, rules] send in
      await send(.compared(from.id, to.id, try await Self.comparison(from, to, scanHistory, rules)))
    } catch: { error, send in
      ModuleLog.app.failure("Two scans couldn't be compared", error)
      await send(.compared(from.id, to.id, ScanComparison(grew: [], shrank: [])))
    }
    .cancellable(id: CancelID.compare, cancelInFlight: true)
  }

  /// A folder a rule knows, or a project's packages, is listed as a whole.
  private static func comparison(
    _ from: ScanSnapshot, _ to: ScanSnapshot, _ scanHistory: ScanHistoryClient, _ rules: RulesClient
  ) async throws -> ScanComparison {
    let before = try await scanHistory.folders(from.id)
    let after = try await scanHistory.folders(to.id)
    return ScanComparison.between(before, after) { path in
      let folder = path.reduce(to.root) { $0.appending(path: $1, directoryHint: .isDirectory) }
      return path.last == "node_modules" || rules.verdict(folder).ruleID != nil
    }
  }

  // MARK: Report

  private func export(_ action: Action, _ state: inout State) -> Effect<Action> {
    switch action {
    case .exportTapped:
      state.export = Export(date: date.now)
      refresh(&state)
      guard let to = state.scans.first(where: { state.scans.previous(to: $0) != nil }),
        let from = state.scans.previous(to: to)
      else { return .none }
      return .run { [scanHistory, rules] send in
        let result = try await Self.comparison(from, to, scanHistory, rules)
        await send(.exportCompared(ReportComparison(root: to.root, comparison: result)))
      } catch: { error, _ in
        ModuleLog.app.failure("The report's comparison couldn't be read", error)
      }

    case let .exportCompared(compared):
      state.export?.compared = compared

    case let .cleanupsIncluded(isOn):
      state.export?.options.cleanups = isOn

    case let .scansIncluded(isOn):
      state.export?.options.scans = isOn

    case let .comparisonIncluded(isOn):
      state.export?.options.comparison = isOn

    case .exportConfirmed:
      state.export?.isSaving = true

    case .savingDismissed:
      state.export?.isSaving = false

    case .exportSaved, .exportCancelled:
      state.export = nil

    default:
      break
    }
    refresh(&state)
    return .none
  }

  private func refresh(_ state: inout State) {
    guard let export = state.export else { return }
    let report = HistoryReport(
      date: export.date, home: homeFolder(), items: state.items, scans: state.scans, compared: export.compared
    )
    state.export?.text = report.markdown(export.options)
  }
}

private enum HomeFolderKey: DependencyKey {
  static var liveValue: @Sendable () -> URL { { HomeFolder.real } }
  static var testValue: @Sendable () -> URL { { URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory) } }
}

extension DependencyValues {
  /// Replaced by `~` wherever a path is written out.
  public var homeFolder: @Sendable () -> URL {
    get { self[HomeFolderKey.self] }
    set { self[HomeFolderKey.self] = newValue }
  }
}
