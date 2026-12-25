import Dependencies
@testable import FolderAccessKit
import Foundation
import Testing

/// Nothing here touches the disk: bookmarks are the path as text.
struct FolderAccessStoreTests {
  private let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
  private let saved = LockIsolated<[String: Data]>([:])

  private func store(picking: String?) -> FolderAccessStore {
    FolderAccessStore(
      home: home,
      load: { [saved] key in saved.value[key] },
      save: { [saved] data, key in saved.withValue { $0[key] = data } },
      bookmark: { Data($0.path(percentEncoded: false).utf8) },
      resolve: { String(bytes: $0, encoding: .utf8).map { URL(filePath: $0) } },
      exists: { !$0.path().hasSuffix("/.android/") },
      pick: { _ in picking.map { URL(filePath: $0) } }
    )
  }

  private func granted(_ store: FolderAccessStore) -> [AccessFolder.Kind] {
    store.folders().filter(\.isGranted).map(\.kind)
  }

  @Test func keepsTheFolderThatWasAskedFor() async throws {
    let store = store(picking: "/Users/someone/.npm")
    #expect(try await store.choose(.npm) == .granted)
    #expect(granted(store) == [.npm])
    store.revoke(.npm)
    #expect(granted(store).isEmpty)
  }

  @Test(arguments: ["/", "/Users/someone", "/Users/someone/Documents", "/Users/someone/.npm/_cacache"])
  func keepsNoAccessToAnyOtherFolder(path: String) async throws {
    let store = store(picking: path)
    #expect(try await store.choose(.npm) == .wrongFolder)
    #expect(saved.value.isEmpty)
  }

  @Test func closingThePanelKeepsNothing() async throws {
    #expect(try await store(picking: nil).choose(.home) == .cancelled)
    #expect(saved.value.isEmpty)
  }

  @Test func aBookmarkThatMovedNoLongerCounts() {
    saved.withValue { $0["folderAccess.gradle"] = Data("/Users/someone/.Trash/.gradle".utf8) }
    #expect(granted(store(picking: nil)).isEmpty)
  }

  @Test func writesPathsAsThePersonDoes() {
    let home = FolderAccessStore.realHome
    #expect(AccessFolder(kind: .home, url: home).shortPath == "~")
    #expect(AccessFolder(kind: .npm, url: AccessFolder.Kind.npm.url(home: home)).shortPath == "~/.npm")
    #expect(AccessFolder(kind: .simulatorRuntimes, url: URL(filePath: "/Library/x")).shortPath == "/Library/x")
  }

  @Test func saysWhatIsNotOnThisMac() {
    let folders = store(picking: nil).folders()
    #expect(folders.first { $0.kind == .android }?.isPresent == false)
    #expect(folders.first { $0.kind == .npm }?.isPresent == true)
  }
}
