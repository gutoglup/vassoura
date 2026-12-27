@testable import AppFeature
import ComposableArchitecture
import FolderAccessKit
import Foundation
import ScanKit
import Testing

/// What a full scan reads in the App Store edition.
@MainActor
struct SandboxScanTests {
  /// The fake home folder the tests run with.
  private let home = URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory)

  private func requests(granted: [URL]) async -> [ScanRequest] {
    let requests = LockIsolated<[ScanRequest]>([])
    var state = AppFeature.State()
    state.isSandboxed = true
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.folderAccess.open = { granted }
      $0.date = .constant(Date(timeIntervalSinceReferenceDate: 0))
      $0.fileEvents.cursor = { _ in nil }
      $0.scanClient.scan = { request in
        requests.withValue { $0.append(request) }
        return AsyncThrowingStream { $0.finish() }
      }
    }
    store.exhaustivity = .off
    await store.send(.scanButtonTapped)
    await store.finish()
    #expect((store.state.folderAccess != nil) == requests.value.isEmpty)
    return requests.value
  }

  @Test func asksForAccessInsteadOfScanningWithoutAny() async {
    #expect(await requests(granted: []).isEmpty)
    // Outside the home folder: it is not what the scan reads.
    #expect(await requests(granted: [URL(filePath: "/Library/Developer/CoreSimulator")]).isEmpty)
  }

  @Test func scansTheWholeHomeFolderWhenItIsGranted() async {
    let requests = await requests(granted: [home])
    #expect(requests.map(\.root) == [home])
    #expect(requests.first?.onlyFolders == nil)
  }

  @Test func scansOnlyTheFoldersGiven() async {
    let npm = home.appending(path: ".npm", directoryHint: .isDirectory)
    let requests = await requests(granted: [npm])
    #expect(requests.map(\.root) == [home])
    #expect(requests.first?.onlyFolders == [npm])
  }

  @Test func leavesPhotoLibrariesUnreadUnlessPicturesIsChosen() async {
    #expect(await requests(granted: [home]).first?.skipsMediaLibraries == true)
    let pictures = home.appending(path: "Pictures", directoryHint: .isDirectory)
    #expect(await requests(granted: [home, pictures]).first?.skipsMediaLibraries == false)
  }

  @Test func askingForTheLibrariesScansThemFromThenOn() async {
    @Shared(.appStorage("measuresMediaLibraries")) var isAskedFor = false
    $isAskedFor.withLock { $0 = true }
    #expect(await requests(granted: [home]).first?.skipsMediaLibraries == false)
  }
}
