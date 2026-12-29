import Foundation
@testable import ScanKit
import Testing

struct UnreadableFolderTests {
  @Test func theIndexRemembersWhichFolderCouldNotBeRead() async throws {
    let base = FileManager.default.temporaryDirectory.appending(path: "vassoura-unread-\(UUID().uuidString)")
    let root = base.appending(path: "home")
    let locked = root.appending(path: "locked")
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path())
      try? FileManager.default.removeItem(at: base)
    }
    for folder in [locked, root.appending(path: "open")] {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path())

    let index = ScanIndex(file: base.appending(path: "index/scan.sqlite"))
    for try await event in ScanClient.liveValue.scan(ScanRequest(root: root)) {
      if case let .finished(result) = event {
        try await index.save(result, finishedAt: .now)
      }
    }

    let folders = try #require(try await index.load()).folders
    #expect(folders.filter(\.isUnreadable).map(\.name) == ["locked"])
  }

  @Test func anUpdateMarksTheUnreadableFoldersItAdds() async throws {
    let base = FileManager.default.temporaryDirectory.appending(path: "vassoura-unread-\(UUID().uuidString)")
    let root = base.appending(path: "home")
    let locked = root.appending(path: "new/locked")
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path())
      try? FileManager.default.removeItem(at: base)
    }
    try FileManager.default.createDirectory(at: root.appending(path: "old"), withIntermediateDirectories: true)

    let index = ScanIndex(file: base.appending(path: "index/scan.sqlite"))
    let cursor = EventCursor(eventID: 1, volume: "volume")
    let first = try await Scanner(request: ScanRequest(root: root)) { _ in }.run()
    try await index.save(first, finishedAt: .now, cursor: cursor)

    for folder in [locked, root.appending(path: "new/open"), root.appending(path: "new/Photos Library.photoslibrary")] {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path())
    _ = try await index.update(FileChanges(folders: [[]], subtrees: [], cursor: cursor), at: .now)

    let added = try await index.children(of: ["new"])
    #expect(Set(added.filter(\.isUnreadable).map(\.name)) == ["locked", "Photos Library.photoslibrary"])
    #expect(added.count == 3)
    #expect(try await index.children(of: []).filter(\.isUnreadable).isEmpty)
  }
}
