import Foundation
import Testing

@testable import CleanKit

@Suite struct ExplainableFoldersTests {
  @Test(arguments: [
    ("Library/Caches/com.example.viewer", true), ("old-stuff", true), ("Documents", false),
    ("Documents/project", false), ("Library/Mail", false), ("Library", false), (".ssh", false),
  ])
  func describesOnlyWhatIsNotPrivateAndNeverDeletesIt(path: String, allowed: Bool) throws {
    let home = URL.temporaryDirectory.appending(path: "vassoura-\(UUID().uuidString)").resolvingSymlinksInPath()
    defer { try? FileManager.default.removeItem(at: home) }
    let folder = home.appending(path: path)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    #expect(ExplainableFoldersClient(home: home).allows(folder) == allowed)
    #expect(FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
  }
}
