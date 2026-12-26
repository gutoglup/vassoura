import Foundation
@testable import ScanKit
import Testing

struct OnlyFoldersTests {
  @Test func readsOnlyTheFoldersGiven() async throws {
    let manager = FileManager.default
    let home = manager.temporaryDirectory.appending(path: "vassoura-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? manager.removeItem(at: home) }
    for path in ["Library/Caches/tool", "Library/Developer", "Documents", ".npm"] {
      let folder = home.appending(path: path, directoryHint: .isDirectory)
      try manager.createDirectory(at: folder, withIntermediateDirectories: true)
      try Data(count: 10_000).write(to: folder.appending(path: "file"))
    }
    let only = ["Library/Caches", "Library/Caches/tool", "Library/Developer", ".npm"]
      .map { home.appending(path: $0, directoryHint: .isDirectory) }

    let result = try await Scanner(request: ScanRequest(root: home, onlyFolders: only)) { _ in }.run()

    let names = result.folders.map(\.name).dropFirst().sorted()
    #expect(names == [".npm", "Caches", "Developer", "Library", "tool"])
    // Three files: nothing is counted twice, and Documents is never read.
    #expect(result.fileCount == 3)
    let library = try #require(result.folders.first { $0.name == "Library" })
    #expect(library.fileCount == 0)
    #expect(result.totalBytes > library.totalBytes)
  }
}
