@testable import AppFeature
import AutomationKit
import ComposableArchitecture
import Foundation
import Testing

@MainActor
@Suite("MenuBarFeature")
struct MenuBarFeatureTests {
  @Test func readsTheFreeSpaceAndKeepsItCurrent() async {
    let free = LockIsolated<Int64>(212_400_000_000)
    let clock = TestClock()
    let store = TestStore(initialState: MenuBarFeature.State()) {
      MenuBarFeature()
    } withDependencies: {
      $0.volume.freeBytes = { _ in free.value }
      $0.continuousClock = clock
      $0.automation.policy = { AutomationPolicy() }
      $0.date = .constant(.now)
      $0.calendar = .current
    }

    let task = await store.send(.task)
    await store.receive(.refresh)
    await store.receive(.freeSpaceLoaded(212_400_000_000)) { $0.freeBytes = 212_400_000_000 }
    #expect(store.state.shortFree == "212 GB")
    #expect(!store.state.isLow)

    free.setValue(18_900_000_000)
    await clock.advance(by: MenuBarFeature.refreshEvery)
    await store.receive(.refresh)
    await store.receive(.freeSpaceLoaded(18_900_000_000)) { $0.freeBytes = 18_900_000_000 }
    #expect(store.state.shortFree == "18 GB")
    #expect(store.state.isLow)

    await task.cancel()
  }

  @Test func warnsOnlyBelowTheChosenLimit() {
    var state = MenuBarFeature.State()
    state.freeBytes = 15_000_000_000
    #expect(state.isLow)

    state.$limitGB.withLock { $0 = 10 }
    #expect(!state.isLow)

    state.freeBytes = 0
    state.$limitGB.withLock { $0 = 0 }
    #expect(!state.isLow)
  }

  @Test func saysNothingWhenTheFreeSpaceIsUnknown() {
    let state = MenuBarFeature.State()
    #expect(state.shortFree == nil)
    #expect(!state.isLow)
  }
}
