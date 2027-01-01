@testable import AppFeature
import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit
import Testing

@MainActor
@Suite("Search shared by Folders and Sweep")
struct ProjectSearchTests {
  private let now = Date(timeIntervalSinceReferenceDate: 100_000_000)

  private func scan(updatedAfter seconds: TimeInterval = 0) -> IndexedScan {
    IndexedScan(
      root: URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory),
      finishedAt: now, totalBytes: 100, unreadableCount: 0, folders: [],
      updatedAt: now.addingTimeInterval(seconds)
    )
  }

  nonisolated private static func verdict(_ url: URL) -> FolderVerdict {
    func rule(_ status: FolderVerdict.Status, _ id: String) -> FolderVerdict {
      FolderVerdict(status: status, owner: "Tests", explanation: "A test folder.", ruleID: id)
    }
    return switch url.lastPathComponent {
    case "Archives": rule(.review, "xcode.archives")
    case "Caches": rule(.canSweep, "tests.caches")
    case "Documents": rule(.protected, "user.documents")
    default: .unrecognized
    }
  }

  /// Walks `paths` as the index does: a folder is seen only if its parents were opened.
  nonisolated private static func walk(_ paths: [[String]], _ visit: ([String]) -> FolderVisit) -> [FoundFolder] {
    var opened: Set<[String]> = [[]]
    return paths.compactMap { path in
      guard opened.contains(path.dropLast()) else { return nil }
      let answer = visit(path)
      if answer == .descend || answer == .takeAndDescend { opened.insert(path) }
      guard answer == .take || answer == .takeAndDescend else { return nil }
      return FoundFolder(path: path, totalBytes: 10, lastModified: nil, lastAccessed: nil)
    }
  }

  private func store(
    searches: LockIsolated<Int>, inspected: LockIsolated<[String]>
  ) -> TestStoreOf<AppFeature> {
    let paths = [
      ["app"], ["app", "node_modules"],
      ["Archives"], ["Archives", "Caches"], ["Archives", "node_modules"],
      ["Documents"], ["Documents", "Caches"],
    ]
    var state = AppFeature.State()
    state.lastScan = scan()
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.date = .constant(now)
      $0.volume.freeBytes = { _ in 500 }
      $0.scanHistory.setSweepable = { _, _ in }
      $0.rules.verdict = { Self.verdict($0) }
      $0.scanHistory.snapshots = { [] }
      $0.cleaner.appCheck = { { _ in nil } }
      $0.cleaner.canRun = { _ in true }
      $0.scanIndex.find = { visit in
        searches.withValue { $0 += 1 }
        return Self.walk(paths, visit)
      }
      $0.nodeProjects.inspect = { url in
        inspected.withValue { $0.append(url.deletingLastPathComponent().lastPathComponent) }
        return NodeProject(packageManager: .npm, lastActive: .distantPast, changes: .none)
      }
    }
    store.exhaustivity = .off
    return store
  }

  private func finish(_ store: TestStoreOf<AppFeature>) async {
    await store.finish()
    await store.skipReceivedActions()
  }

  @Test(arguments: [false, true])
  func searchesAndReadsEachProjectOnceForBothScreens(sweepFirst: Bool) async {
    let searches = LockIsolated(0)
    let inspected = LockIsolated<[String]>([])
    let store = store(searches: searches, inspected: inspected)
    let screens: [AppFeature.Action] = [.folders(.scanChanged), .sweep(.scanChanged)]

    for screen in sweepFirst ? screens.reversed() : screens { await store.send(screen) }
    await finish(store)

    #expect(searches.value == 1)
    #expect(inspected.value.sorted() == ["Archives", "app"])
    // Folders looks inside what is only to review; Sweep suggests it whole.
    #expect(
      Set(store.state.folders.sweepable?.map(\.path) ?? [])
        == [["Archives", "Caches"], ["Archives", "node_modules"], ["app", "node_modules"]]
    )
    #expect(Set(store.state.sweep.items.map(\.path)) == [["Archives"], ["app", "node_modules"]])
    #expect(!store.state.sweep.isSearching)
    #expect(!store.state.folders.isInspectingProjects)
  }

  @Test func comingBackToAScreenKeepsWhatWasFound() async {
    let searches = LockIsolated(0)
    let store = store(searches: searches, inspected: LockIsolated([]))
    await store.send(.folders(.scanChanged))
    await finish(store)
    let projects = store.state.folders.projects

    await store.send(.folders(.scanChanged))
    await store.send(.sweep(.scanChanged))
    await finish(store)

    #expect(searches.value == 1)
    #expect(!projects.isEmpty)
    #expect(store.state.folders.projects == projects)
  }

  @Test func searchesAgainWhenTheScanChanges() async {
    let searches = LockIsolated(0)
    let inspected = LockIsolated<[String]>([])
    let store = store(searches: searches, inspected: inspected)
    await store.send(.folders(.scanChanged))
    await finish(store)

    await store.send(.indexUpdated(scan(updatedAfter: 60)))
    await store.send(.sweep(.scanChanged))
    await store.send(.folders(.scanChanged))
    await finish(store)

    #expect(searches.value == 2)
    #expect(inspected.value.count == 4)
  }
}
