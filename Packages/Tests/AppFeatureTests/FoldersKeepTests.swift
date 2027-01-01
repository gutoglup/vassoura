@testable import AppFeature
import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit
import Testing

@MainActor
@Suite("FoldersFeature keep for good")
struct FoldersKeepTests {
  private let now = Date(timeIntervalSinceReferenceDate: 100_000_000)

  private func folder(_ name: String, bytes: Int64, daysAgo: Double) -> IndexedFolder {
    IndexedFolder(
      id: 1, name: name, totalBytes: bytes, lastModified: now.addingTimeInterval(-86_400 * daysAgo),
      lastAccessed: nil, childCount: 0
    )
  }

  private func store(_ folders: [IndexedFolder]) -> TestStoreOf<FoldersFeature> {
    let scan = IndexedScan(
      root: URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory),
      finishedAt: now, totalBytes: 100, unreadableCount: 0, folders: folders
    )
    let store = TestStore(initialState: FoldersFeature.State(scan: scan)) {
      FoldersFeature()
    } withDependencies: {
      $0.date = .constant(now)
      $0.volume.freeBytes = { _ in 500 }
      $0.scanIndex.children = { _ in [] }
      $0.cleaner.refusalToTrash = { _, _ in nil }
      $0.nodeProjects.inspect = { _ in nil }
      $0.scanHistory.snapshots = { [] }
      $0.rules.verdict = { _ in .unrecognized }
    }
    store.exhaustivity = .off
    return store
  }

  /// Keeping from Folders marks the row and writes the list; suggesting again takes both back.
  @Test func keepingAFolderFromFoldersMarksItAndCanBeUndone() async {
    let kept = LockIsolated<[URL]>([])
    let store = store([folder("Projects", bytes: 90, daysAgo: 1)])
    store.dependencies.keptFolders.load = { kept.value }
    store.dependencies.keptFolders.keep = { url in kept.withValue { $0.append(url) } }
    store.dependencies.keptFolders.stopKeeping = { url in kept.withValue { $0.removeAll { $0 == url } } }
    await store.send(.scanChanged)
    await store.receive(\.freeSpaceLoaded)

    await store.send(.keepTapped(["Projects"]))
    #expect(kept.value.map(\.lastPathComponent) == ["Projects"])
    #expect(store.state.rows.map(\.isKept) == [true])

    await store.send(.suggestAgainTapped(["Projects"]))
    #expect(kept.value.isEmpty)
    #expect(store.state.rows.map(\.isKept) == [false])
  }

  /// A kept folder is not in the sweepable total, whether it was kept before the search or from Folders.
  @Test func keptFoldersLeaveTheSweepableTotal() async {
    let kept = LockIsolated<[URL]>([URL(filePath: "/tmp/fake-home/Projects", directoryHint: .isDirectory)])
    let store = store([folder("Projects", bytes: 90, daysAgo: 1), folder("Cache", bytes: 40, daysAgo: 1)])
    store.dependencies.keptFolders.load = { kept.value }
    store.dependencies.keptFolders.keep = { url in kept.withValue { $0.append(url) } }
    store.dependencies.keptFolders.stopKeeping = { url in kept.withValue { $0.removeAll { $0 == url } } }
    let projects = FoundFolder(path: ["Projects"], totalBytes: 90, lastModified: nil, lastAccessed: nil)
    let cache = FoundFolder(path: ["Cache"], totalBytes: 40, lastModified: nil, lastAccessed: nil)

    await store.send(.sweepableFound([projects, cache]))
    #expect(store.state.sweepableBytes == 40)

    kept.setValue([])
    await store.send(.sweepableFound([projects, cache]))
    #expect(store.state.sweepableBytes == 130)

    kept.setValue([URL(filePath: "/tmp/fake-home/Projects", directoryHint: .isDirectory)])
    await store.send(.sweepableFound([projects, cache]))
    await store.send(.keepTapped(["Cache"]))
    #expect(store.state.sweepableBytes == 0)
  }
}
