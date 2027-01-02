@testable import AlertKit
@testable import AppFeature
import AutomationKit
import CleanKit
import ComposableArchitecture
import Foundation
import Testing

@MainActor
struct WeeklyReportTests {
  private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

  private func store(firstRunDaysAgo days: Double, posted: LockIsolated<[String]>) -> TestStoreOf<MenuBarFeature> {
    let run = AutomationRun(
      date: now.addingTimeInterval(-days * 86_400), skippedForRunner: days < 7
    )
    let recent = AutomationRun(date: now.addingTimeInterval(-3_600), skippedForRunner: true)
    var policy = AutomationPolicy()
    policy.isEnabled = true
    let store = TestStore(initialState: MenuBarFeature.State()) {
      MenuBarFeature()
    } withDependencies: {
      $0.automation.policy = { [policy] in policy }
      $0.automation.runs = { [run, recent] }
      $0.alerts.postReport = { body in
        posted.withValue { $0.append(body) }
        return true
      }
      $0.volume.freeBytes = { _ in nil }
      $0.date = .constant(now)
      $0.calendar = .current
    }
    store.exhaustivity = .off
    return store
  }

  @Test func announcesTheReportAWeekAfterTheFirstRunAndOnlyOnce() async {
    let posted = LockIsolated<[String]>([])
    let store = store(firstRunDaysAgo: 8, posted: posted)

    await store.send(.refresh)
    await store.finish()
    await store.send(.refresh)
    await store.finish()

    #expect(posted.value.count == 1)
  }

  @Test func waitsForTheFirstWeek() async {
    let posted = LockIsolated<[String]>([])
    let store = store(firstRunDaysAgo: 2, posted: posted)

    await store.send(.refresh)
    await store.finish()

    #expect(posted.value.isEmpty)
  }

  @Test func opensTheReportFromTheNotification() async {
    let store = store(firstRunDaysAgo: 2, posted: LockIsolated([]))

    await store.send(.alertAnswered(.openReport)) { $0.reportRequests = 1 }
  }
}

@MainActor
struct WeeklyReportPutBackTests {
  private let record = CleanRecord(
    date: Date(timeIntervalSinceReferenceDate: 800_000_000), path: "/Users/me/app/build", result: .movedToTrash,
    trashed: TrashedItem(trashPath: "/Users/me/.Trash/build", device: 7, fileID: 42)
  )

  @Test func marksTheFolderRestoredWhenItWentBack() async {
    let store = TestStore(initialState: WeeklyReportFeature.State()) {
      WeeklyReportFeature()
    } withDependencies: {
      $0.cleaner.putBack = { _ in .success(()) }
    }

    await store.send(.putBackTapped(record))
    await store.receive(\.putBackFinished) {
      $0.restored = ["/Users/me/.Trash/build"]
    }
  }

  @Test func saysWhyAFolderCouldNotGoBack() async {
    let store = TestStore(initialState: WeeklyReportFeature.State()) {
      WeeklyReportFeature()
    } withDependencies: {
      $0.cleaner.putBack = { _ in .failure(.placeTaken) }
    }

    await store.send(.putBackTapped(record))
    await store.receive(\.putBackFinished) {
      $0.notes = ["/Users/me/.Trash/build": HistoryFeature.message(for: .placeTaken)]
    }
    #expect(store.state.restored.isEmpty)
  }
}
