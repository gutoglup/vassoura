@testable import AppFeature
import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit
import Testing

/// The explanation of the used space is offered only on the startup disk.
@MainActor
@Suite("FoldersFeature space explanation")
struct FoldersSpaceOfferTests {
  private let now = Date(timeIntervalSinceReferenceDate: 100_000_000)

  private func store(startup: Bool) -> TestStoreOf<FoldersFeature> {
    let scan = IndexedScan(
      root: URL(filePath: "/tmp/fake-disk", directoryHint: .isDirectory),
      finishedAt: now, totalBytes: 100, unreadableCount: 0,
      folders: [IndexedFolder(
        id: 1, name: "Projects", totalBytes: 100, lastModified: now, lastAccessed: nil, childCount: 0)]
    )
    let store = TestStore(initialState: FoldersFeature.State(scan: scan)) {
      FoldersFeature()
    } withDependencies: {
      $0.date = .constant(now)
      $0.volume.freeBytes = { _ in 500 }
      $0.volume.space = { _ in
        VolumeSpace(totalBytes: 500, importantFreeBytes: 100, plainFreeBytes: 100, isStartupDisk: startup)
      }
      $0.scanIndex.children = { _ in [] }
      $0.nodeProjects.inspect = { _ in nil }
      $0.scanHistory.snapshots = { [] }
      $0.rules.verdict = { _ in .unrecognized }
    }
    store.exhaustivity = .off
    return store
  }

  @Test func notOfferedOnAnotherDisk() async {
    let store = store(startup: false)

    await store.send(.scanChanged)
    await store.receive(\.freeSpaceLoaded) { $0.freeBytes = 500 }
    #expect(!store.state.isSpaceExplanationOffered)

    // Asking for it anyway opens nothing and reads nothing.
    await store.send(.spaceExplanationPresented(true))
    #expect(!store.state.isExplainingSpace)
    #expect(store.state.spaceReading == nil)
  }

  @Test func offeredOnTheStartupDisk() async {
    let store = store(startup: true)

    await store.send(.scanChanged)
    await store.receive(\.freeSpaceLoaded) { $0.freeBytes = 500 }
    #expect(store.state.isSpaceExplanationOffered)
  }
}
