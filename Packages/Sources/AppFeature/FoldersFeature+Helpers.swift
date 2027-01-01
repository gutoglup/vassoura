import CleanKit
import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit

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
    return loadTogether(wanted.filter { state.children[$0] == nil })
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

  /// A `node_modules` that no rule speaks for.
  static func isProjectPackages(_ path: Path, _ verdict: FolderVerdict) -> Bool {
    path.last == "node_modules" && verdict.ruleID == nil
  }

  static func url(of path: Path, in root: URL) -> URL {
    path.reduce(root) { $0.appending(path: $1, directoryHint: .isDirectory) }
  }
}

extension FoldersFeature {
  /// The scan changed: reads again what is open, the free space and what grew.
  func reduceScanChanged(_ state: inout State) -> Effect<Action> {
    guard let scan = state.scan else { return .none }
    let root = scan.root
    // What is closed now may have changed by the time it is opened again.
    let open = state.expanded.union(state.revealed)
    state.children = state.children.filter { open.contains($0.key) }
    // Only a known other disk turns the explanation off: an unknown one keeps it.
    state.isSpaceExplanationOffered = volume.space(root)?.isStartupDisk != false
    rebuild(&state)
    return .merge(
      .send(.guess(.scanChanged(scan.finishedAt))),
      .run { [volume] send in await send(.freeSpaceLoaded(volume.freeBytes(root))) },
      // Open folders stay open: read their new contents.
      loadTogether(state.expanded.union(state.revealed)),
      searchByName(state),
      // After the list is shown: comparing with a week ago reads the history.
      loadGrowth(root),
      // The selected folder may have changed, or its app may have quit.
      state.removal?.status == .reviewing ? .none : checkRemoval(&state)
    )
  }
}
