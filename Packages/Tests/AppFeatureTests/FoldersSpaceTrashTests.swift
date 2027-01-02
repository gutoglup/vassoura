@testable import AppFeature
import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit
import Testing

/// The explanation of the used space reads the Trash of the disk it explains,
/// the Trash of an external disk included. Fake values only.
@MainActor
@Suite("FoldersFeature space Trash")
struct FoldersSpaceTrashTests {
  private let now = Date(timeIntervalSinceReferenceDate: 100_000_000)
  private let mount = URL(filePath: "/Volumes/Backup", directoryHint: .isDirectory)

  private func store(startup: Bool) -> TestStoreOf<FoldersFeature> {
    let scan = IndexedScan(
      root: mount.appending(path: "Projects", directoryHint: .isDirectory),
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
        VolumeSpace(
          totalBytes: 500, importantFreeBytes: 100, plainFreeBytes: 100, isStartupDisk: startup,
          mountPoint: self.mount)
      }
      $0.space.trashBytes = { _ in 42 }
      $0.space.snapshotDates = { [now] }
      $0.scanIndex.children = { _ in [] }
      $0.nodeProjects.inspect = { _ in nil }
      $0.scanHistory.snapshots = { [] }
      $0.rules.verdict = { _ in .unrecognized }
    }
    store.exhaustivity = .off
    return store
  }

  @Test func externalDiskReadsItsOwnTrash() async {
    let store = store(startup: false)

    await store.send(.spaceExplanationPresented(true))
    await store.receive(\.spaceLoaded)
    #expect(store.state.isExplainingSpace)
    #expect(store.state.spaceReading?.trashBytes == 42)
    #expect(store.state.spaceReading?.trashFolder == TrashFolder.url(
      on: VolumeSpace(
        totalBytes: 500, importantFreeBytes: 100, plainFreeBytes: 100, isStartupDisk: false,
        mountPoint: mount),
      home: HomeFolder.real, user: getuid()))
    // Snapshots are local to the startup disk and are not read here.
    #expect(store.state.spaceReading?.snapshotDates == nil)
  }
}
