@testable import AppFeature
import ComposableArchitecture
import Foundation
import ScanKit
import Testing

@MainActor
struct DisksFeatureTests {
  private let disk = Volume(url: URL(filePath: "/Volumes/Backup"), name: "Backup", totalBytes: 100, freeBytes: 40)

  @Test func forgetsADiskThatWasEjected() async {
    var state = DisksFeature.State()
    state.volumes = [disk]
    state.selected = disk.url
    state.listing = DisksFeature.Listing(totalBytes: 60, unreadableCount: 0, folders: [])
    let store = TestStore(initialState: state) {
      DisksFeature()
    } withDependencies: {
      $0.volume.volumes = { [] }
    }

    await store.send(.refresh) {
      $0.volumes = []
      $0.selected = nil
      $0.listing = nil
    }
  }

  @Test func listsTheLargestFoldersFirstAndLeavesTheSavedScanAlone() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "vassoura-disk-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    for (path, bytes) in [("small", 10_000), ("big/inner", 200_000)] {
      let folder = root.appending(path: path)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try Data(count: bytes).write(to: folder.appending(path: "file"))
    }
    // `scanIndex` is left unimplemented: any use of it fails the test.
    let store = TestStore(initialState: DisksFeature.State()) {
      DisksFeature()
    } withDependencies: {
      $0.scanClient = .liveValue
    }
    store.exhaustivity = .off

    await store.send(.volumeSelected(root))
    await store.receive(\.scanFinished, timeout: .seconds(5))

    let folders = try #require(store.state.listing?.folders)
    #expect(folders.map(\.url.lastPathComponent) == ["big", "small"])
    #expect(folders.first?.children?.map(\.url.lastPathComponent) == ["inner"])
    #expect(FileManager.default.fileExists(atPath: root.appending(path: "big/inner/file").path()))
  }

  @Test func saysWhenADiskCannotBeRead() async {
    let store = TestStore(initialState: DisksFeature.State()) {
      DisksFeature()
    } withDependencies: {
      $0.scanClient.scan = { _ in
        AsyncThrowingStream { $0.finish(throwing: CocoaError(.fileReadNoPermission)) }
      }
    }

    await store.send(.volumeSelected(disk.url)) {
      $0.selected = disk.url
      $0.isScanning = true
    }
    await store.receive(\.scanFailed) {
      $0.isScanning = false
      $0.failed = true
    }
  }
}
