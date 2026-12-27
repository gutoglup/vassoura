import Foundation
import Testing

@testable import ScanKit

private func tree() throws -> URL {
  let root = URL.temporaryDirectory.appending(path: "vassoura-\(UUID().uuidString)", directoryHint: .isDirectory)
  let inside = root.appending(path: "Pictures/Photos Library.photoslibrary/originals", directoryHint: .isDirectory)
  try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
  try Data(repeating: 1, count: 64_000).write(to: inside.appending(path: "a.jpg"))
  return root
}

@Suite struct PhotoLibraryTests {
  @Test(arguments: [true, false])
  func aSkippedLibraryIsReportedAndNotRead(skips: Bool) async throws {
    let root = try tree()
    defer { try? FileManager.default.removeItem(at: root) }
    let result = try await Scanner(request: ScanRequest(root: root, skipsMediaLibraries: skips)) { _ in }.run()
    #expect(result.unreadable.map(\.url.lastPathComponent) == (skips ? ["Photos Library.photoslibrary"] : []))
    #expect(result.folders.contains { $0.name == "originals" } == !skips)
    #expect((result.fileCount == 0) == skips)
  }

  @Test(arguments: [
    "Pictures/Photos Library.photoslibrary", "Music/Music", "Music/iTunes", "Movies/TV",
    "Music/Old.musiclibrary", "Movies/Home.tvlibrary",
  ])
  func knowsTheGuardedLibraries(path: String) {
    #expect(isMediaLibrary(path.components(separatedBy: "/")))
  }

  @Test(arguments: ["Music", "Music/Stems", "Projects/Music/Music", "Movies/Edits/TV", "Pictures"])
  func leavesOtherFoldersAlone(path: String) {
    #expect(!isMediaLibrary(path.components(separatedBy: "/")))
  }
}
