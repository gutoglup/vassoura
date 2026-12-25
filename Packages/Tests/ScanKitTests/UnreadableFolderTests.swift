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
}
