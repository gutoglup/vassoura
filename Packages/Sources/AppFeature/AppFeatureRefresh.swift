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
