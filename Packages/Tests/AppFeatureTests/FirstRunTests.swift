@testable import AppFeature
import ComposableArchitecture
import DiskAccessKit
import ScanKit
import Testing

@MainActor
struct FirstRunTests {
  @Test func guideClosesByItselfOnceAccessIsThere() async {
    let store = TestStore(initialState: AppFeature.State(diskAccess: .limited)) {
      AppFeature()
    }

    await store.send(.accessGuideTapped) { $0.isShowingAccessGuide = true }
    await store.send(.diskAccessChecked(.limited))
    await store.send(.diskAccessChecked(.granted)) {
      $0.diskAccess = .granted
      $0.isShowingAccessGuide = false
    }
  }

  @Test func notNowClosesTheGuideAndStaysLimited() async {
    var state = AppFeature.State(diskAccess: .limited)
    state.isShowingAccessGuide = true
    let store = TestStore(initialState: state) { AppFeature() }

    await store.send(.accessGuideDismissed) { $0.isShowingAccessGuide = false }
    #expect(store.state.isLimitedMode)
  }

  @Test func cancelStopsTheFirstScanAndSavesNothing() async {
    let stopped = LockIsolated(false)
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.date = .constant(.now)
      $0.fileEvents.cursor = { _ in nil }
      $0.scanClient.scan = { _ in
        // Never finishes on its own.
        AsyncThrowingStream { continuation in
          continuation.onTermination = { _ in stopped.setValue(true) }
        }
      }
    }

    // `scanIndex.save` is left unimplemented: calling it would fail the test.
    await store.send(.scanButtonTapped) { $0.isScanning = true }
    await store.send(.cancelScanTapped) { $0.isScanning = false }
    await store.finish()
    #expect(stopped.value)
  }
}
