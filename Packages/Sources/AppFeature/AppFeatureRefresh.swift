import ComposableArchitecture
import Foundation
import LogKit
import ScanKit

/// Bringing the stored scan up to date without reading everything.
extension AppFeature {
  func readChanges(below root: URL, since cursor: EventCursor, _ send: Send<Action>) async throws {
    guard let changes = await fileEvents.changes(root, cursor) else {
      try Task.checkCancellation()
      await send(.fullScanNeeded)
      return
    }
    switch try await scanIndex.update(changes, date.now) {
    case .unchanged: break
    case .changed: await send(.indexUpdated(try await scanIndex.load()))
    case .needsFullScan: await send(.fullScanNeeded)
    }
  }

  /// Reads the cleaned folders again first, so the sizes are right at once, and
  /// then whatever else changed: an official command may reach other folders.
  func refreshCleaned(_ state: inout State, folders: [[String]], movedToTrash: Bool) -> Effect<Action> {
    guard let root = state.lastScan?.root else { return .send(.fullScanNeeded) }
    var pending = state.refresh ?? Refresh()
    // Folders of a refresh still running are read by this one.
    pending.folders.formUnion(folders)
    pending.movedToTrash = pending.movedToTrash || movedToTrash
    // A scan already running may have read what is gone now: start it over.
    pending.needsFullScan = pending.needsFullScan || state.isScanning
    state.refresh = pending
    state.isScanning = false
    // The update cancelled below is not running any more.
    state.isUpdating = false
    state.progress = nil
    state.scanFailed = false

    let run: Effect<Action> = .run { [self, pending] send in
      try await read(pending, below: root, send)
      await send(.refreshFinished)
    } catch: { error, send in
      guard !(error is CancellationError) else { return }
      ModuleLog.app.failure("The cleaned folders couldn't be read again", error)
      await send(.fullScanNeeded)
      await send(.refreshFinished)
    }
    .cancellable(id: CancelID.refresh, cancelInFlight: true)
    return .concatenate(.cancel(id: CancelID.scan), run)
  }

  private func read(_ refresh: Refresh, below root: URL, _ send: Send<Action>) async throws {
    let trash = refresh.movedToTrash ? [".Trash"] : nil
    switch try await scanIndex.refresh(Array(refresh.folders), trash, date.now) {
    case .unchanged: break
    case .changed: await send(.indexUpdated(try await scanIndex.load()))
    case .needsFullScan:
      await send(.fullScanNeeded)
      return
    }
    if refresh.needsFullScan {
      await send(.fullScanNeeded)
    } else if let cursor = try await scanIndex.cursor() {
      // Without a cursor, as with only some folders granted, the app runs no
      // command, so nothing else changed.
      try await readChanges(below: root, since: cursor, send)
    }
  }
}

extension AppFeature {
  /// Reads again only what changed since the stored scan. A full scan
  /// cancels this, and replaces whatever it did. An update already running
  /// is left to finish, so coming back to the app doesn't start it over.
  func updateScan(_ state: inout State) -> Effect<Action> {
    guard let scan = state.lastScan, !state.isScanning, !state.isUpdating else { return .none }
    // What is being cleaned is scanned again when it ends.
    if case .cleaning = state.sweep.phase { return .none }
    // The refresh after a cleanup reads the changes itself.
    guard state.refresh == nil else { return .none }
    state.isUpdating = true
    let root = scan.root
    let finishedAt = scan.finishedAt
    // Returning to the app never opens the folder-access sheet: a full scan
    // it would start waits for a request when no folder is granted.
    let canScan = scanRequest(state) != nil
    return .run { [self] send in
      guard let cursor = try await scanIndex.cursor() else {
        // Without a list of changes, a full scan is the only way to be sure.
        // Done again only once the last one is old: it reads everything.
        try Task.checkCancellation()
        await send(.indexUpdateFinished)
        if canScan, date.now.timeIntervalSince(finishedAt) >= Self.fullScanInterval {
          await send(.fullScanNeeded)
        }
        return
      }
      try await readChanges(below: root, since: cursor, send)
      await send(.indexUpdateFinished)
    } catch: { error, send in
      guard !(error is CancellationError) else { return }
      ModuleLog.app.failure("The stored scan couldn't be updated", error)
      await send(.indexUpdateFinished)
      if canScan { await send(.fullScanNeeded) }
    }
    .cancellable(id: CancelID.scan)
  }
}
