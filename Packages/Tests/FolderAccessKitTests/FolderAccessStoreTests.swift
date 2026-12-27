import Dependencies
@testable import FolderAccessKit
import Foundation
import Testing

/// Nothing here touches the disk: bookmarks are the path as text.
struct FolderAccessStoreTests {
  private let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
  private let saved = LockIsolated<[String: Data]>([:])

  private func store(picking: String?, isStale: Bool = false) -> FolderAccessStore {
    FolderAccessStore(
      home: home,
      load: { [saved] key in saved.value[key] },
      save: { [saved] data, key in saved.withValue { $0[key] = data } },
      bookmark: { Data($0.path(percentEncoded: false).utf8) },
      resolve: { String(bytes: $0, encoding: .utf8).map { (URL(filePath: $0), isStale) } },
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

  @Test func writesAStaleBookmarkAgain() {
    saved.withValue { $0["folderAccess.npm"] = Data("/Users/someone/.npm/".utf8) }
    var store = store(picking: nil, isStale: true)
    store.bookmark = { _ in Data("/Users/someone/.npm".utf8) }
    #expect(granted(store) == [.npm])
    #expect(saved.value["folderAccess.npm"] == Data("/Users/someone/.npm".utf8))
  }

  @Test func keepsAStaleBookmarkThatCannotBeWrittenAgain() {
    let old = Data("/Users/someone/.npm".utf8)
    saved.withValue { $0["folderAccess.npm"] = old }
    var store = store(picking: nil, isStale: true)
    store.bookmark = { _ in throw CocoaError(.fileWriteNoPermission) }
    #expect(granted(store) == [.npm])
    #expect(saved.value["folderAccess.npm"] == old)
  }

  @Test func opensOnlyWhatStillLeadsToItsFolder() {
    saved.withValue {
      $0["folderAccess.npm"] = Data("/Users/someone/.npm".utf8)
      $0["folderAccess.gradle"] = Data("/Users/someone/.Trash/.gradle".utf8)
    }
    let started = LockIsolated<[String]>([])
    var store = store(picking: nil)
    store.start = { url in started.withValue { $0.append(url.lastPathComponent) } }
    #expect(store.open().map(\.lastPathComponent) == [".npm"])
    #expect(started.value == [".npm"])
  }

  @Test func saysWhichAccessWasLost() {
    saved.withValue {
      $0["folderAccess.gradle"] = Data("/Users/someone/.Trash/.gradle".utf8)
      $0["folderAccess.npm"] = Data([0xFF, 0xFE])
    }
    var store = store(picking: nil, isStale: true)
    // A folder that moved is never renewed: that would follow it elsewhere.
    store.bookmark = { _ in throw CocoaError(.featureUnsupported) }
    #expect(store.folders().filter(\.isLost).map(\.kind) == [.npm, .gradle])
    #expect(granted(store).isEmpty)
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
