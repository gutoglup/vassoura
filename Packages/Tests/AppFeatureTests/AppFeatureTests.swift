@testable import AppFeature
import ComposableArchitecture
import DiskAccessKit
import Foundation
import ScanKit
import Testing

@MainActor
@Suite("AppFeature")
struct AppFeatureTests {
  @Test func onAppearChecksDiskAccessAndEntersLimitedMode() async {
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .limited }
      $0.scanIndex.load = { nil }
    }

    await store.send(.onAppear) {
      $0.hasLoadedIndex = true
    }
    await store.receive(.diskAccessChecked(.limited)) {
      $0.diskAccess = .limited
    }
    await store.receive(.indexLoaded(nil))
    #expect(store.state.isLimitedMode)
  }

  @Test func becomingActiveChecksAgainAfterAccessIsGranted() async {
    let store = TestStore(initialState: AppFeature.State(diskAccess: .limited)) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .granted }
    }

    await store.send(.becameActive)
    await store.receive(.diskAccessChecked(.granted)) {
      $0.diskAccess = .granted
    }
    #expect(!store.state.isLimitedMode)
  }

  @Test func openSettingsAsksTheClient() async {
    let opened = LockIsolated(false)
    let store = TestStore(initialState: AppFeature.State(diskAccess: .limited)) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.openSettings = { opened.setValue(true) }
    }

    await store.send(.openDiskAccessSettingsTapped)
    await store.finish()
    #expect(opened.value)
  }

  @Test func theSweepScreenSaysWhatItIsWaitingFor() {
    var state = AppFeature.State()
    #expect(state.sweepActivity == nil)
    state.sweep.isSearching = true
    #expect(state.sweepActivity == .searching)
    state.isScanning = true
    #expect(state.sweepActivity == .scanning)

    // The scan ended and the search didn't start yet.
    var scanned = AppFeature.State()
    scanned.lastScan = IndexedScan(
      root: URL(filePath: "/tmp/fake-home"), finishedAt: Date(timeIntervalSinceReferenceDate: 0),
      totalBytes: 0, unreadableCount: 0, folders: []
    )
    #expect(scanned.sweepActivity == .searching)
  }

  @Test func selectingASectionChangesTheVisibleScreen() async {
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    }

    await store.send(.sectionSelected(.sweep)) {
      $0.section = .sweep
    }
    await store.send(.sectionSelected(.history)) {
      $0.section = .history
    }
  }
}

@MainActor
@Suite("AppFeature scan index")
struct AppFeatureScanIndexTests {
  private let previous = IndexedScan(
    root: URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory),
    finishedAt: Date(timeIntervalSinceReferenceDate: 0),
    totalBytes: 10,
    unreadableCount: 0,
    folders: []
  )

  @Test func showsThePreviousScanBeforeRefreshingIt() async {
    let requested = LockIsolated<[URL]>([])
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .granted }
      $0.scanIndex.load = { [previous] in previous }
      $0.scanIndex.cursor = { nil }
      $0.fileEvents.cursor = { _ in nil }
      // A refresh that never reports anything: the old scan must stay.
      $0.scanClient.scan = { request in
        requested.withValue { $0.append(request.root) }
        return AsyncThrowingStream { $0.finish() }
      }
      $0.date = .constant(.now)
    }

    await store.send(.onAppear) { $0.hasLoadedIndex = true }
    await store.receive(.diskAccessChecked(.granted)) { $0.diskAccess = .granted }
    await store.receive(.indexLoaded(previous)) {
      $0.lastScan = previous
      $0.isUpdating = true
    }
    await store.receive(.indexUpdateFinished) { $0.isUpdating = false }
    await store.receive(.fullScanNeeded) { $0.isScanning = true }
    await store.finish()
    #expect(requested.value == [previous.root])
  }

  @Test func aFailedScanKeepsThePreviousOne() async {
    struct Failure: Error {}
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.scanClient.scan = { _ in AsyncThrowingStream { $0.finish(throwing: Failure()) } }
      $0.fileEvents.cursor = { _ in nil }
      $0.date = .constant(.now)
    }

    await store.send(.scanButtonTapped) { $0.isScanning = true }
    await store.receive(.scanFailed) {
      $0.isScanning = false
      $0.scanFailed = true
    }
  }

  /// `previous` after something was read again.
  private var updated: IndexedScan {
    IndexedScan(
      root: previous.root, finishedAt: previous.finishedAt, totalBytes: 4, unreadableCount: 0, folders: [],
      updatedAt: Date(timeIntervalSinceReferenceDate: 60)
    )
  }

  private let cleaned = AppFeature.Action.sweep(.delegate(.cleaned(folders: [["a"]], movedToTrash: true)))

  // No full scan and no cleaner: both are left unimplemented.
  @Test func afterACleanupOnlyWhatWasCleanedIsReadAgain() async {
    let asked = LockIsolated<[[[String]]]>([])
    var state = AppFeature.State(diskAccess: .granted)
    state.lastScan = previous
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.scanIndex.refresh = { [updated] folders, trash, _ in
        asked.withValue { $0.append(folders + [trash ?? []]) }
        return .changed
      }
      $0.scanIndex.load = { [updated] in updated }
      $0.scanIndex.cursor = { nil }
      $0.date = .constant(.now)
    }

    await store.send(cleaned) {
      $0.refresh = AppFeature.Refresh(folders: [["a"]], movedToTrash: true)
    }
    #expect(store.state.sweepActivity == .updating)
    await store.receive(.indexUpdated(updated)) { $0.lastScan = updated }
    await store.receive(.refreshFinished) { $0.refresh = nil }
    #expect(asked.value == [[["a"], [".Trash"]]])
  }

  /// `lastScan.root` ends with a slash when it is read from the index, and not always elsewhere.
  @Test(arguments: [URL.DirectoryHint.isDirectory, .notDirectory])
  func whatHistoryPutBackIsReadAgain(hint: URL.DirectoryHint) async {
    let asked = LockIsolated<[[[String]]]>([])
    var state = AppFeature.State(diskAccess: .granted)
    state.lastScan = IndexedScan(
      root: URL(filePath: "/tmp/home", directoryHint: hint), finishedAt: previous.finishedAt, totalBytes: 1,
      unreadableCount: 0, folders: []
    )
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.scanIndex.refresh = { folders, _, _ in
        asked.withValue { $0.append(folders) }
        return .unchanged
      }
      $0.scanIndex.cursor = { nil }
      $0.date = .constant(.now)
    }

    // The second one is beside the scanned folder, not in it.
    let paths = ["/tmp/home/web shop/node_modules", "/tmp/home-old/cache"]
    await store.send(.history(.delegate(.restored(paths: paths)))) {
      $0.refresh = AppFeature.Refresh(folders: [["web shop", "node_modules"]], movedToTrash: false)
    }
    await store.receive(.refreshFinished) { $0.refresh = nil }
    #expect(asked.value == [[["web shop", "node_modules"]]])
  }

  @Test func afterACleanupWhatElseChangedIsReadToo() async {
    let changes = FileChanges(folders: [["b"]], cursor: EventCursor(eventID: 2, volume: "volume"))
    let applied = LockIsolated<[FileChanges]>([])
    var state = AppFeature.State(diskAccess: .granted)
    state.lastScan = previous
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.scanIndex.refresh = { _, _, _ in .unchanged }
      $0.scanIndex.cursor = { EventCursor(eventID: 1, volume: "volume") }
      $0.fileEvents.changes = { _, _ in changes }
      $0.scanIndex.update = { changes, _ in
        applied.withValue { $0.append(changes) }
        return .unchanged
      }
      $0.date = .constant(.now)
    }

    await store.send(cleaned) {
      $0.refresh = AppFeature.Refresh(folders: [["a"]], movedToTrash: true)
    }
    await store.receive(.refreshFinished) { $0.refresh = nil }
    #expect(applied.value == [changes])
  }

  @Test func aScanCutShortByACleanupStartsOver() async {
    let requested = LockIsolated(0)
    var state = AppFeature.State(diskAccess: .granted)
    state.lastScan = previous
    state.isScanning = true
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.scanIndex.refresh = { _, _, _ in .unchanged }
      $0.scanClient.scan = { _ in
        requested.withValue { $0 += 1 }
        return AsyncThrowingStream { $0.finish() }
      }
      $0.fileEvents.cursor = { _ in nil }
      $0.date = .constant(.now)
    }

    await store.send(cleaned) {
      $0.isScanning = false
      $0.refresh = AppFeature.Refresh(folders: [["a"]], movedToTrash: true, needsFullScan: true)
    }
    await store.receive(.fullScanNeeded) { $0.isScanning = true }
    await store.receive(.refreshFinished) { $0.refresh = nil }
    await store.finish()
    #expect(requested.value == 1)
  }

  @Test func aRefreshThatFailsFallsBackToAFullScan() async {
    struct Failure: Error {}
    var state = AppFeature.State(diskAccess: .granted)
    state.lastScan = previous
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.scanIndex.refresh = { _, _, _ in throw Failure() }
      $0.scanClient.scan = { _ in AsyncThrowingStream { $0.finish() } }
      $0.fileEvents.cursor = { _ in nil }
      $0.date = .constant(.now)
    }

    await store.send(cleaned) {
      $0.refresh = AppFeature.Refresh(folders: [["a"]], movedToTrash: true)
    }
    await store.receive(.fullScanNeeded) { $0.isScanning = true }
    await store.receive(.refreshFinished) { $0.refresh = nil }
  }

  @Test func comingBackDoesNotInterruptTheRefreshAfterACleanup() async {
    var state = AppFeature.State(diskAccess: .granted)
    state.lastScan = previous
    state.refresh = AppFeature.Refresh(folders: [["a"]])
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .granted }
    }

    await store.send(.becameActive)
    await store.receive(.diskAccessChecked(.granted))
  }

  @Test func comingBackUpdatesOnlyWhatChanged() async {
    let cursor = EventCursor(eventID: 1, volume: "volume")
    let changes = FileChanges(folders: [["a"]], cursor: cursor)
    let updated = IndexedScan(
      root: previous.root, finishedAt: previous.finishedAt, totalBytes: 20, unreadableCount: 0, folders: [],
      updatedAt: Date(timeIntervalSinceReferenceDate: 60)
    )
    var state = AppFeature.State(diskAccess: .granted)
    state.lastScan = previous
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .granted }
      $0.scanIndex.cursor = { cursor }
      $0.fileEvents.changes = { _, _ in changes }
      $0.scanIndex.update = { _, _ in .changed }
      $0.scanIndex.load = { updated }
      $0.date = .constant(.now)
    }

    // No full scan: `scanClient` is left unimplemented.
    await store.send(.becameActive) { $0.isUpdating = true }
    await store.receive(.diskAccessChecked(.granted))
    await store.receive(.indexUpdated(updated)) { $0.lastScan = updated }
    await store.receive(.indexUpdateFinished) { $0.isUpdating = false }
  }

  @Test func nothingIsUpdatedWhileCleaning() async {
    var state = AppFeature.State(diskAccess: .granted)
    state.lastScan = previous
    state.sweep.phase = .cleaning(SweepFeature.Run(batch: []))
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .granted }
    }

    await store.send(.becameActive)
    await store.receive(.diskAccessChecked(.granted))
  }

  @Test func droppedEventsFallBackToAFullScan() async {
    var state = AppFeature.State(diskAccess: .granted)
    state.lastScan = previous
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .granted }
      $0.scanIndex.cursor = { EventCursor(eventID: 1, volume: "volume") }
      $0.fileEvents.changes = { _, _ in nil }
      $0.fileEvents.cursor = { _ in nil }
      $0.scanClient.scan = { _ in AsyncThrowingStream { $0.finish() } }
      $0.date = .constant(.now)
    }

    await store.send(.becameActive) { $0.isUpdating = true }
    await store.receive(.diskAccessChecked(.granted))
    await store.receive(.fullScanNeeded) {
      $0.isScanning = true
      $0.isUpdating = false
    }
    await store.receive(.indexUpdateFinished)
  }
}

@MainActor
@Suite("Widget links")
struct WidgetLinkTests {
  @Test func sweepLinkOpensSweep() {
    #expect(WidgetLink.section(for: WidgetLink.sweep) == .sweep)
  }

  @Test func otherLinksOpenNothing() {
    #expect(WidgetLink.section(for: URL(string: "vassoura://history")!) == nil)
    #expect(WidgetLink.section(for: URL(string: "https://example.com/sweep")!) == nil)
  }

  @Test func openingTheLinkSelectsSweep() async {
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    }
    await store.send(.openedURL(WidgetLink.sweep)) {
      $0.section = .sweep
    }
  }

  @Test func anUnknownLinkChangesNothing() async {
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    }
    await store.send(.openedURL(URL(string: "vassoura://history")!))
  }
}
