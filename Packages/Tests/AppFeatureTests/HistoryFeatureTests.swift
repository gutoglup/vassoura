import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit
import SecretsKit
import Testing

@testable import AppFeature
@testable import CleanKit

private let gigabyte: Int64 = 1_000_000_000
private let home = URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory)
private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

private let older = ScanSnapshot(id: 1, finishedAt: start, root: home, totalBytes: gigabyte)
private let newer = ScanSnapshot(id: 2, finishedAt: start + 86_400, root: home, totalBytes: 3 * gigabyte)

private typealias Result = CleanRecord.Result

private func record(_ name: String, at offset: TimeInterval, result: Result = .movedToTrash) -> CleanRecord {
  CleanRecord(
    date: start + offset, path: "/tmp/fake-home/\(name)", result: result,
    freedBytes: 0, trashedBytes: gigabyte, note: result == .notCleaned ? "Failed at /tmp/fake-home/x" : nil
  )
}

private func item(_ record: CleanRecord) -> CleanedItem {
  CleanedItem(record, verdict: .unrecognized, home: home)
}

@MainActor
@Suite("HistoryFeature")
struct HistoryFeatureTests {
  private func store(_ state: HistoryFeature.State = .init()) -> TestStoreOf<HistoryFeature> {
    TestStore(initialState: state) {
      HistoryFeature()
    } withDependencies: {
      $0.cleaner.history = { [record("a", at: 10)] }
      $0.scanHistory.snapshots = { [newer, older] }
      $0.scanHistory.folders = { id in ["grown": id == 1 ? gigabyte : 3 * gigabyte] }
      $0.rules.verdict = { _ in .unrecognized }
      $0.date = .constant(start)
    }
  }

  private var loaded: HistoryFeature.State {
    var state = HistoryFeature.State()
    state.items = [item(record("a", at: 10))]
    state.scans = [newer, older]
    state.entries = HistoryEntry.timeline(items: state.items, scans: state.scans)
    state.isLoaded = true
    return state
  }

  private var comparison: ScanComparison {
    ScanComparison(
      grew: [FolderChange(path: ["grown"], bytesBefore: gigabyte, bytesAfter: 3 * gigabyte)], shrank: []
    )
  }

  @Test func loadsScansAndCleanups() async {
    let store = store()
    await store.send(.appeared)
    await store.receive(\.loaded) {
      $0.items = [item(record("a", at: 10))]
      $0.scans = [newer, older]
      $0.entries = HistoryEntry.timeline(items: $0.items, scans: $0.scans)
      $0.isLoaded = true
    }
    #expect(store.state.entries.map(\.id).first == "scan-2")
    #expect(store.state.canCompare)
  }

  @Test func itemsCleanedCloseTogetherAreOneCleanup() {
    let items = [record("a", at: 0), record("b", at: 60), record("c", at: 3600)].map(item)
    let entries = HistoryEntry.timeline(items: items, scans: [])
    let sizes = entries.map { entry in
      if case let .cleanup(batch) = entry.kind { batch.count } else { 0 }
    }
    #expect(sizes == [1, 2])
  }

  @Test func comparesTheLastTwoScans() async {
    let store = store(loaded)
    await store.send(.compareTapped) {
      $0.compare = HistoryFeature.Compare(from: older, to: newer)
    }
    await store.receive(\.compared) {
      $0.compare?.comparison = comparison
    }
    await store.send(.backTapped) { $0.compare = nil }
  }

  @Test func openingAScanShowsWhatChanged() async {
    let store = store(loaded)
    await store.send(.rowToggled("scan-2")) { $0.expanded = ["scan-2"] }
    await store.receive(\.changesLoaded) { $0.changes["scan-2"] = comparison }
    await store.send(.rowToggled("scan-2")) { $0.expanded = [] }
  }

  @Test func theReportWritesPathsFromTheHomeFolder() async {
    let store = store(loaded)
    store.exhaustivity = .off
    await store.send(.exportTapped)
    await store.receive(\.exportCompared)
    let text = store.state.export?.text ?? ""
    #expect(text.contains("~/a"))
    #expect(text.contains("~/grown"))
    #expect(!text.contains("fake-home"))

    await store.send(.cleanupsIncluded(false))
    #expect(store.state.export?.text.contains(heading(.historyReportCleanupsTitle)) == false)
  }

  private func heading(_ title: LocalizedStringResource) -> String {
    "## " + String(localized: title)
  }

  /// A key is kept only in the Keychain, and a report is something people send around.
  @Test func theExportedReportNeverReadsOrHoldsAKey() async {
    let key = "sk-test-only-0123456789"
    let reads = LockIsolated(0)
    let store = TestStore(initialState: loaded) {
      HistoryFeature()
    } withDependencies: {
      $0.scanHistory.folders = { id in ["grown": id == 1 ? gigabyte : 3 * gigabyte] }
      $0.rules.verdict = { _ in .unrecognized }
      $0.scanHistory.snapshots = { [] }
      $0.date = .constant(start)
      $0.secrets.read = { _ in
        reads.withValue { $0 += 1 }
        return APIKey(key)
      }
    }
    store.exhaustivity = .off

    // Every section at once, so nothing the report can say is left out.
    await store.send(.exportTapped)
    await store.receive(\.exportCompared)
    let text = store.state.export?.text ?? ""
    let sections = [.historyReportCleanupsTitle, .historyReportScansTitle, .historyReportGrewTitle].map(heading)
    #expect(sections.allSatisfy(text.contains))
    #expect(!text.contains(key))
    #expect(reads.value == 0)
  }

  @Test func aFailureNoteNeverNamesTheHomeFolder() {
    let cleaned = item(record("a", at: 0, result: .notCleaned))
    #expect(cleaned.detail == "Failed at ~/x")
    #expect(HomePath.short("/Users/sample/x", home: URL(filePath: "/Users/sample/")) == "~/x")
  }

  @Test func putBackRefusalIsSaidAndKeptOnTheItem() async {
    let record = record("a", at: 10)
    let store = TestStore(initialState: loaded) {
      HistoryFeature()
    } withDependencies: {
      $0.cleaner.putBack = { _ in .failure(.placeTaken) }
    }

    await store.send(.putBackTapped(record))
    await store.receive(\.putBackFinished) {
      $0.putBackNotes[record.path] = String(localized: .historyPutBackRefusalPlaceTaken)
    }
  }

  @Test func putBackAllTriesEveryItemOfTheCleanup() async {
    let first = record("a", at: 10)
    let second = record("b", at: 10)
    let store = TestStore(initialState: loaded) {
      HistoryFeature()
    } withDependencies: {
      $0.cleaner.putBack = { _ in .failure(.placeTaken) }
    }

    await store.send(.putBackAll([first, second]))
    await store.receive(\.putBackTapped)
    await store.receive(\.putBackTapped)
    await store.receive(\.putBackFinished) {
      $0.putBackNotes[first.path] = String(localized: .historyPutBackRefusalPlaceTaken)
    }
    await store.receive(\.putBackFinished) {
      $0.putBackNotes[second.path] = String(localized: .historyPutBackRefusalPlaceTaken)
    }
  }

  @Test func aPutBackTellsTheRestoredPathsSoTheTotalsAreRead() async {
    let record = record("a", at: 10)
    let store = TestStore(initialState: loaded) {
      HistoryFeature()
    } withDependencies: {
      $0.cleaner.putBack = { _ in .success(()) }
      $0.cleaner.history = { [] }
      $0.scanHistory.snapshots = { [] }
    }
    store.exhaustivity = .off

    await store.send(.putBackTapped(record))
    await store.receive(\.putBackFinished)
    await store.receive(\.delegate.restored)
  }
}
