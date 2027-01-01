import CleanKit
import ComposableArchitecture
import Foundation
import LogKit
import RulesKit
import ScanKit

/// The rows of the list, built from the tree.
extension FoldersFeature {
  /// What stays the same from one level of the tree to the next.
  private struct Listing {
    var state: State
    var matches: NameMatches?
    var now: Date
    var kept: [URL]
  }

  /// Keeps a folder for good: no cleanup removes it, and it is not suggested again.
  /// It leaves the sweepable total at once, as it leaves the Sweep list.
  func keep(_ path: Path, _ state: inout State) {
    guard change(path, &state, { try keptFolders.keep($0) }) else { return }
    state.sweepable?.removeAll { $0.path == path }
  }

  /// The folders the person keeps are not in the sweepable total. An unreadable list leaves them in.
  func withoutKept(_ found: [FoundFolder], _ state: State) -> [FoundFolder] {
    guard let root = state.scan?.root, let kept = try? keptFolders.load() else { return found }
    return found.filter { KeptFolders.overlaps(SweepFeature.url(of: $0.path, in: root), kept) == nil }
  }

  /// Puts a kept folder back among the suggestions. Nothing else changes.
  func suggestAgain(_ path: Path, _ state: inout State) {
    change(path, &state) { try keptFolders.stopKeeping($0) }
  }

  /// Writes the list for the folder at `path` and rebuilds the rows. False when nothing was written.
  @discardableResult
  private func change(_ path: Path, _ state: inout State, _ write: (URL) throws -> Void) -> Bool {
    guard let url = state.rows.first(where: { $0.path == path })?.url else { return false }
    do {
      try write(url)
    } catch {
      ModuleLog.app.failure("The kept folder couldn't be changed", error)
      return false
    }
    rebuild(&state)
    return true
  }

  func rebuild(_ state: inout State) {
    guard let scan = state.scan else {
      state.rows = []
      return
    }
    // An unreadable list marks nothing: the cleaner refuses the folders anyway.
    state.rows = rows(
      of: scan.folders, under: [], at: scan.root,
      in: Listing(state: state, matches: NameMatches(state), now: date.now, kept: (try? keptFolders.load()) ?? [])
    )
  }

  /// Depth first. A filtered-out folder still shows when something open
  /// inside it passes, so the match keeps its place in the tree.
  private func rows(
    of folders: [IndexedFolder], under parent: Path, at url: URL, in listing: Listing
  ) -> [Row] {
    let (state, matches, now) = (listing.state, listing.matches, listing.now)
    let kept = listing.kept
    let branches = folders.map { folder -> [Row] in
      let path = parent + [folder.name]
      let folderURL = url.appending(path: folder.name, directoryHint: .isDirectory)
      let isOpen = state.isOpen(path)
      // A closing folder already shows as closed, with its rows still there.
      let isExpanded = isOpen && !state.closing.contains(path)
      let inside = isOpen
        ? rows(of: state.children[path] ?? [], under: path, at: folderURL, in: listing)
        : []
      let loadFailed = isExpanded && state.loadFailed.contains(path)
      let isMatch = matches?.shows(path, state) ?? true
      // The way to a match stays when closed by hand, to be opened again.
      let leadsToMatch = !state.isFiltering && matches?.ancestors.contains(path) == true
      // What the search hides is not worth asking the rules about: there can be thousands.
      guard isMatch || leadsToMatch || !inside.isEmpty || loadFailed else { return [] }
      var verdict = rules.verdict(folderURL)
      var lastUsed = [folder.lastModified, folder.lastAccessed].compactMap { $0 }.max()
      // The dates of installed packages say nothing about use.
      if Self.isProjectPackages(path, verdict) { lastUsed = nil }
      let project = verdict.status == .protected ? nil : state.projects[path]
      if let project {
        verdict = project.verdict(now: now)
        lastUsed = project.lastActive
      }
      let build = verdict.status == .protected ? nil : state.buildProjects[path]
      if let build {
        verdict = build.verdict(now: now)
        lastUsed = build.lastActive
      }
      let row = Row(
        path: path,
        url: folderURL,
        sizeInBytes: folder.totalBytes,
        lastUsed: lastUsed,
        verdict: verdict,
        project: project,
        buildProject: build,
        isExpandable: folder.childCount > 0,
        isExpanded: isExpanded,
        motion: motion(of: path, state),
        isUnreadable: folder.isUnreadable,
        loadFailed: loadFailed,
        isKept: kept.contains { $0.standardizedFileURL.path == folderURL.standardizedFileURL.path }
      )
      let passes = isMatch
        && (!state.onlySweepable || row.verdict.status == .canSweep)
        && (!state.onlyOld || isOld(row.lastUsed, now: now))
      // A filter or a search must not hide a failure behind "no match".
      return passes || leadsToMatch || !inside.isEmpty || row.loadFailed ? [row] + inside : []
    }
    // Each folder moves together with what is open inside it.
    return branches.sorted { isBefore($0.first, $1.first, state.order) }.flatMap { $0 }
  }

  func isBefore(_ first: Row?, _ second: Row?, _ order: Order) -> Bool {
    guard let first, let second else { return false }
    switch order {
    case .size:
      break
    case .name:
      return Self.isNameBefore(first.name, second.name)
    case .lastUsed:
      // What was never dated goes last.
      let dates = (first.lastUsed ?? .distantFuture, second.lastUsed ?? .distantFuture)
      if dates.0 != dates.1 { return dates.0 < dates.1 }
    }
    if first.sizeInBytes != second.sizeInBytes { return first.sizeInBytes > second.sizeInBytes }
    return Self.isNameBefore(first.name, second.name)
  }
}
