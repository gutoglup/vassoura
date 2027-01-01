@testable import AlertKit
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
        $0.scanHistory.snapshots = { [] }
      $0.volume.freeBytes = { _ in free.value }
      $0.continuousClock = clock
      $0.alerts.post = { _ in true }
      $0.alerts.responses = { AsyncStream { $0.finish() } }
      $0.date = .constant(.now)
      $0.automation.policy = { AutomationPolicy() }
      $0.calendar = .current
    }

    // The alert's mark is shared, so it can change before its action is received.
    store.exhaustivity = .off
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
    await store.receive(.alertPosted(true))

    await task.cancel()
  }

  @Test func alertsOncePerDropAndAgainAfterRemindMeLater() async {
    let posted = LockIsolated<[LowSpaceAlert]>([])
    let now = LockIsolated(Date(timeIntervalSinceReferenceDate: 1_000))
    let store = TestStore(initialState: MenuBarFeature.State()) {
      MenuBarFeature()
    } withDependencies: {
        $0.scanHistory.snapshots = { [] }
      $0.alerts.post = { alert in
        posted.withValue { $0.append(alert) }
        return true
      }
      $0.date = DateGenerator { now.value }
    }
    store.exhaustivity = .off

    await store.send(.sweepableChanged(47_700_000_000))
    await store.send(.freeSpaceLoaded(18_200_000_000))
    await store.send(.freeSpaceLoaded(18_100_000_000))
    // A little above the limit is not yet a new drop.
    await store.send(.freeSpaceLoaded(20_500_000_000))
    await store.send(.freeSpaceLoaded(19_900_000_000))
    await store.finish()
    #expect(posted.value == [
      LowSpaceAlert(freeBytes: 18_200_000_000, limitGB: 20, sweepableBytes: 47_700_000_000)
    ])

    await store.send(.alertAnswered(.remindLater))
    await store.send(.freeSpaceLoaded(19_900_000_000))
    await store.finish()
    #expect(posted.value.count == 1)
    now.withValue { $0 += MenuBarFeature.remindAfter }
    await store.send(.freeSpaceLoaded(19_900_000_000))
    await store.finish()
    #expect(posted.value.count == 2)

    await store.send(.freeSpaceLoaded(30_000_000_000))
    await store.send(.freeSpaceLoaded(9_000_000_000))
    await store.finish()
    #expect(posted.value.count == 3)
  }

  @Test func saysWhenNotificationsAreNotAllowedAndOpensTheApp() async {
    let store = TestStore(initialState: MenuBarFeature.State()) {
      MenuBarFeature()
    } withDependencies: {
        $0.scanHistory.snapshots = { [] }
      $0.alerts.post = { _ in false }
      $0.date = .constant(.now)
    }

    await store.send(.freeSpaceLoaded(5_000_000_000)) {
      $0.freeBytes = 5_000_000_000
      $0.$alertedGB.withLock { $0 = 20 }
    }
    await store.receive(.alertPosted(false)) { $0.notificationsDenied = true }
    await store.send(.alertAnswered(.open)) { $0.openRequests = 1 }
  }

  @Test func theButtonsStillWorkAfterTheReaderRestarts() async {
    let answers = AlertResponses()
    let now = Date(timeIntervalSinceReferenceDate: 1_000)
    let store = TestStore(initialState: MenuBarFeature.State()) {
      MenuBarFeature()
    } withDependencies: {
        $0.scanHistory.snapshots = { [] }
      $0.volume.freeBytes = { _ in nil }
      $0.continuousClock = TestClock()
      $0.alerts.responses = { answers.stream() }
      $0.date = .constant(now)
      $0.automation.policy = { AutomationPolicy() }
      $0.calendar = .current
    }
    store.exhaustivity = .off

    let first = await store.send(.task)
    let second = await store.send(.task)

    answers.send(.open)
    await store.receive(.alertAnswered(.open)) { $0.openRequests = 1 }
    answers.send(.remindLater)
    await store.receive(.alertAnswered(.remindLater)) {
      $0.$remindAt.withLock { $0 = 1_000 + MenuBarFeature.remindAfter }
    }

    await first.cancel()
    await second.cancel()
  }

  @Test func givesASecondReaderItsOwnStream() async {
    let answers = AlertResponses()
    let stream = answers.stream()
    let first = Task { for await _ in stream {} }
    first.cancel()
    await first.value

    // Nobody is reading: the answer waits for the next reader.
    answers.send(.open)
    var second = answers.stream().makeAsyncIterator()
    #expect(await second.next() == .open)
    answers.send(.remindLater)
    #expect(await second.next() == .remindLater)
  }

  @Test func readsTheNotificationActions() {
    #expect(NotificationCenterDelegate.response(to: "open") == .open)
    #expect(NotificationCenterDelegate.response(to: "remind-later") == .remindLater)
    #expect(NotificationCenterDelegate.response(to: "com.apple.UNNotificationDismissActionIdentifier") == nil)
    let free = Int64(0).formatted(.byteCount(style: .file))
    let body = LowSpaceAlert(freeBytes: 0, limitGB: 10).body
    #expect(body == String(localized: .alertLowSpaceBody(free: free, limit: 10)))
    // A lookup that fails shows the key, or only the arguments.
    #expect(body.contains("GB") && !body.hasPrefix("alert."))
    #expect(!LowSpaceAlert.title.hasPrefix("alert."))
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
