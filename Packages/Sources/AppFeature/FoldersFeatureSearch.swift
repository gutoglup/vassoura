import ComposableArchitecture
import Foundation
import LogKit
import RulesKit
import ScanKit

/// Search by name over the whole scan, and the order of the list.
extension FoldersFeature {
  public enum Order: Equatable, Sendable {
    /// Largest first.
    case size
    case name
    /// Longest unused first: what is most likely to be swept.
    case lastUsed
  }

  public struct NameMatch: Equatable, Sendable {
    public var folder: FoundFolder
    /// Whether the rules alone say it can be swept.
    public var isSweepableByRule: Bool

    public var path: Path { folder.path }
  }

  public struct NameSearch: Equatable, Sendable {
    public var query: String
    public var matches: [NameMatch]
  }

  /// The most matches the list opens the way to.
  public static let matchLimit = 200

  /// How long typing has to pause before the scan is searched.
  public static let searchDelay = Duration.milliseconds(250)

  func changeQuery(_ query: String, _ state: inout State) -> Effect<Action> {
    let previous = state.searchTerm
    state.query = query
    guard state.searchTerm != previous else { return .none }
    guard !state.searchTerm.isEmpty else {
      state.nameSearch = nil
      return .merge(.cancel(id: CancelID.nameSearch), reveal(&state))
    }
    return searchByName(state, after: Self.searchDelay)
  }

  func searchByName(_ state: State, after delay: Duration = .zero) -> Effect<Action> {
    let query = state.searchTerm
    guard let root = state.scan?.root, !query.isEmpty else { return .none }
    return .run { [scanIndex, rules, clock] send in
      if delay > .zero { try await clock.sleep(for: delay) }
      let found = try await scanIndex.find { path in
        path.last?.localizedStandardContains(query) == true ? .takeAndDescend : .descend
      }
      let matches = found.map { folder in
        let url = Self.url(of: folder.path, in: root)
        return NameMatch(folder: folder, isSweepableByRule: rules.verdict(url).status == .canSweep)
      }
      await send(.nameSearched(NameSearch(query: query, matches: matches)))
    } catch: { error, send in
      guard !(error is CancellationError) else { return }
      ModuleLog.app.failure("The search by name failed", error)
      await send(.nameSearched(NameSearch(query: query, matches: [])))
    }
    .cancellable(id: CancelID.nameSearch, cancelInFlight: true)
  }

  /// The matches that pass the filters, in the chosen order, up to the limit.
  private func shownMatches(_ state: State) -> [NameMatch] {
    guard let search = state.nameSearch else { return [] }
    let now = date.now
    let sweepable = Set(state.onlySweepable ? (state.sweepable ?? []).map(\.path) : [])
    return search.matches
      .filter { match in
        (!state.onlySweepable || match.isSweepableByRule || sweepable.contains(match.path))
          && (!state.onlyOld || isOld(lastUsed(match.folder, state), now: now))
      }
      .sorted { first, second in
        switch state.order {
        case .size:
          return first.folder.totalBytes > second.folder.totalBytes
        case .name:
          return Self.isNameBefore(first.path.last, second.path.last)
        case .lastUsed:
          return (lastUsed(first.folder, state) ?? .distantFuture) < (lastUsed(second.folder, state) ?? .distantFuture)
        }
      }
  }

  /// Returns the folders to open so that the matches show.
  func revealMatches(_ state: inout State) -> Set<Path> {
    let matches = shownMatches(state)
    state.hiddenMatches = max(matches.count - Self.matchLimit, 0)
    var wanted: Set<Path> = []
    for match in matches.prefix(Self.matchLimit) {
      for length in 1..<max(match.path.count, 1) {
        wanted.insert(Array(match.path.prefix(length)))
      }
    }
    return wanted
  }

  /// What the list needs to know about a search while it is built.
  struct NameMatches {
    var paths: Set<Path>
    var ancestors: Set<Path> = []

    init?(_ state: State) {
      guard let search = state.nameSearch else { return nil }
      paths = Set(search.matches.map(\.path))
      for path in paths {
        for length in 1..<max(path.count, 1) {
          ancestors.insert(Array(path.prefix(length)))
        }
      }
    }

    /// A match, or something inside a match the person opened by hand.
    func shows(_ path: Path, _ state: State) -> Bool {
      paths.contains(path)
        || (1..<path.count).contains { length in
          let ancestor = Array(path.prefix(length))
          return paths.contains(ancestor) && state.expanded.contains(ancestor)
        }
    }
  }

  static func isNameBefore(_ first: String?, _ second: String?) -> Bool {
    (first ?? "").localizedStandardCompare(second ?? "") == .orderedAscending
  }
}
