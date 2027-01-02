@testable import AppFeature
import ComposableArchitecture
import FolderAccessKit
import Foundation
import ScanKit
import Testing

/// Coming back to the app must not redo work: no full scan right after one,
/// and a running update is not started over.
@MainActor
@Suite("Returning to the app")
struct AppFeatureReturnTests {
  private let now = Date(timeIntervalSinceReferenceDate: 100_000)

  private func scan(finishedAt: Date) -> IndexedScan {
    IndexedScan(
      root: URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory),
      finishedAt: finishedAt, totalBytes: 10, unreadableCount: 0, folders: []
    )
  }

  @Test func returningRightAfterAScanDoesNotScanEverything() async {
    var state = AppFeature.State(diskAccess: .granted)
    state.lastScan = scan(finishedAt: now.addingTimeInterval(-60))
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .granted }
      // No changes to read: the history of changes is missing.
      $0.scanIndex.cursor = { nil }
      // `scanClient` is left unimplemented: a full scan fails the test.
      $0.date = .constant(now)
    }

    await store.send(.becameActive) { $0.isUpdating = true }
    await store.receive(.diskAccessChecked(.granted))
    await store.receive(.indexUpdateFinished) { $0.isUpdating = false }
  }

  @Test func returningLaterWithoutChangesScansAgain() async {
    var state = AppFeature.State(diskAccess: .granted)
    state.lastScan = scan(finishedAt: now.addingTimeInterval(-AppFeature.fullScanInterval))
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .granted }
      $0.scanIndex.cursor = { nil }
      $0.fileEvents.cursor = { _ in nil }
      $0.scanClient.scan = { _ in AsyncThrowingStream { $0.finish() } }
      $0.date = .constant(now)
    }

    await store.send(.becameActive) { $0.isUpdating = true }
    await store.receive(.diskAccessChecked(.granted))
    await store.receive(.indexUpdateFinished) { $0.isUpdating = false }
    await store.receive(.fullScanNeeded) { $0.isScanning = true }
  }

  @Test func activatingAgainDoesNotRestartARunningUpdate() async {
    let cursor = EventCursor(eventID: 1, volume: "volume")
    let changes = FileChanges(folders: [["a"]], cursor: cursor)
    let updated = scan(finishedAt: now.addingTimeInterval(-60))
    let gate = AsyncStream<Void>.makeStream()
    let reads = LockIsolated(0)
    var state = AppFeature.State(diskAccess: .granted)
    state.lastScan = updated
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .granted }
      $0.scanIndex.cursor = { cursor }
      // The first read waits until the test lets it finish.
      $0.fileEvents.changes = { _, _ in
        reads.withValue { $0 += 1 }
        for await _ in gate.stream { break }
        return changes
      }
      $0.scanIndex.update = { _, _ in .changed }
      $0.scanIndex.load = { updated }
      $0.date = .constant(now)
    }

    await store.send(.becameActive) { $0.isUpdating = true }
    await store.receive(.diskAccessChecked(.granted))
    await store.send(.becameActive)
    await store.receive(.diskAccessChecked(.granted))
    gate.continuation.yield()
    gate.continuation.finish()
    await store.receive(.indexUpdated(updated))
    await store.receive(.indexUpdateFinished) { $0.isUpdating = false }
    #expect(reads.value == 1)
  }

  /// Sandboxed with only some folders granted, and no list of changes: right
  /// after a scan, activating does not read the granted folders again.
  @Test func sandboxedPartialAccessDoesNotRescanRightAfterAScan() async {
    let scans = LockIsolated(0)
    var state = AppFeature.State(diskAccess: .granted)
    state.isSandboxed = true
    state.lastScan = scan(finishedAt: now.addingTimeInterval(-60))
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .granted }
      $0.folderAccess.open = { [URL(filePath: "/tmp/fake-home/.npm", directoryHint: .isDirectory)] }
      $0.folderAccess.isSandboxed = { true }
      $0.scanIndex.cursor = { nil }
      $0.scanClient.scan = { _ in
        scans.withValue { $0 += 1 }
        return AsyncThrowingStream { $0.finish() }
      }
      $0.date = .constant(now)
    }
    await store.send(.becameActive) { $0.isUpdating = true }
    await store.receive(.diskAccessChecked(.granted))
    await store.receive(.indexUpdateFinished) { $0.isUpdating = false }
    #expect(scans.value == 0)
  }

  /// Sandboxed with no folder granted, after the interval: activating must not
  /// open the folder-access sheet on its own. The person asks for a scan.
  @Test func returningAfterTheIntervalDoesNotAskForFoldersByItself() async {
    var state = AppFeature.State(diskAccess: .granted)
    state.isSandboxed = true
    state.lastScan = scan(finishedAt: now.addingTimeInterval(-AppFeature.fullScanInterval))
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .granted }
      $0.folderAccess.open = { [] }
      $0.folderAccess.isSandboxed = { true }
      $0.scanIndex.cursor = { nil }
      $0.date = .constant(now)
    }
    await store.send(.becameActive) { $0.isUpdating = true }
    await store.receive(.diskAccessChecked(.granted))
    await store.receive(.indexUpdateFinished) { $0.isUpdating = false }
  }
}
