@testable import AppFeature
import ComposableArchitecture
import FolderAccessKit
import Foundation
import Testing

@MainActor
struct FolderAccessFeatureTests {
  private let folders = [AccessFolder.Kind.home, .npm, .simulatorRuntimes].map {
    AccessFolder(kind: $0, url: URL(filePath: "/tmp/\($0.rawValue)"))
  }

  @Test func offersTheHomeFolderOrAList() async {
    var state = FolderAccessFeature.State()
    state.folders = folders
    let store = TestStore(initialState: state) { FolderAccessFeature() }
    #expect(store.state.shown.map(\.kind) == [.home, .simulatorRuntimes])

    await store.send(.modeSelected(.choose)) { $0.mode = .choose }
    #expect(store.state.shown.map(\.kind) == [.npm, .simulatorRuntimes])
  }

  @Test func saysWhenAnotherFolderWasPicked() async {
    let store = TestStore(initialState: FolderAccessFeature.State()) {
      FolderAccessFeature()
    } withDependencies: {
      $0.folderAccess.choose = { _ in .wrongFolder }
      $0.folderAccess.folders = { [] }
    }

    await store.send(.allowTapped(.npm))
    await store.receive(\.chose) {
      $0.problem = "That is another folder. Choose the one shown, so nothing else is opened."
    }
  }

  @Test func theSetupOpensOnlyInTheSandboxAndOnlyOnce() async {
    for (sandboxed, done, expected) in [(true, false, true), (true, true, false), (false, false, false)] {
      @Shared(.appStorage("folderAccessSetUp")) var isSetUp = false
      $isSetUp.withLock { $0 = done }
      let store = TestStore(initialState: AppFeature.State()) {
        AppFeature()
      } withDependencies: {
        $0.folderAccess.isSandboxed = { sandboxed }
        $0.folderAccess.open = { [] }
        $0.diskAccess.status = { .granted }
        $0.scanIndex.load = { nil }
      }
      store.exhaustivity = .off

      await store.send(.onAppear)
      await store.finish()

      #expect((store.state.folderAccess != nil) == expected)
      // Full Disk Access is not something the sandboxed edition can ask for.
      await store.send(.diskAccessChecked(.limited))
      #expect(store.state.isLimitedMode == !sandboxed)
    }
  }
}
