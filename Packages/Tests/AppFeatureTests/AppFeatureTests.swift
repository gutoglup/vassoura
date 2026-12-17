import AppFeature
import ComposableArchitecture
import DiskAccessKit
import Testing

@MainActor
@Suite("AppFeature")
struct AppFeatureTests {
  @Test func onAppearChecksDiskAccessAndEntersLimitedMode() async {
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.diskAccess.status = { .limited }
    }

    await store.send(.onAppear)
    await store.receive(.diskAccessChecked(.limited)) {
      $0.diskAccess = .limited
    }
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
