import AppFeature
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
      $0.isScanning = true
    }
    await store.finish()
    #expect(requested.value == [previous.root])
  }

  @Test func aFailedScanKeepsThePreviousOne() async {
    struct Failure: Error {}
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.scanClient.scan = { _ in AsyncThrowingStream { $0.finish(throwing: Failure()) } }
      $0.date = .constant(.now)
    }

    await store.send(.scanButtonTapped) { $0.isScanning = true }
    await store.receive(.scanFailed) {
      $0.isScanning = false
      $0.scanFailed = true
    }
  }

  @Test func cleaningSomethingStartsANewScan() async {
    let requested = LockIsolated(0)
    var state = AppFeature.State()
    state.isScanning = true
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.scanClient.scan = { _ in
        requested.withValue { $0 += 1 }
        return AsyncThrowingStream { $0.finish() }
      }
      $0.date = .constant(.now)
    }

    // Even with a scan running: it may have read what is gone now.
    await store.send(.sweep(.delegate(.cleaned)))
    await store.finish()
    #expect(requested.value == 1)
  }
}
