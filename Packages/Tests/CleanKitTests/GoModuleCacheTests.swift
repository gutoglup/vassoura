@testable import CleanKit
import Foundation
@testable import RulesKit
import Testing

/// Go writes each module version read-only, folders included. The cache folder itself stays writable, so moving it
/// away must still work. The test moves it within the same volume, which is how the Trash is reached.
struct GoModuleCacheTests {
  private func makeModuleCache(in root: URL) throws -> URL {
    let manager = FileManager.default
    let mod = root.appending(path: "pkg/mod", directoryHint: .isDirectory)
    let version = mod.appending(path: "github.com/x/y@v1.0.0", directoryHint: .isDirectory)
    let sub = version.appending(path: "sub", directoryHint: .isDirectory)
    try manager.createDirectory(at: sub, withIntermediateDirectories: true)
    let files = [version.appending(path: "a.go"), sub.appending(path: "b.go")]
    for file in files {
      try Data("package x\n".utf8).write(to: file)
      try manager.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path(percentEncoded: false))
    }
    for folder in [sub, version, mod.appending(path: "github.com/x"), mod.appending(path: "github.com")] {
      try manager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path(percentEncoded: false))
    }
    return mod
  }

  /// Makes everything writable again so the scratch folder can be deleted.
  private func release(_ root: URL) {
    let manager = FileManager.default
    guard let items = manager.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
    for case let item as URL in items {
      try? manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: item.path(percentEncoded: false))
    }
    try? manager.removeItem(at: root)
  }

  /// "Move to Trash" calls `trashItem`, as `CleanClient` does. The Trash copy is read-only too, so it is unlocked
  /// before it is removed, and the real Trash keeps nothing from the test.
  @Test func aReadOnlyModuleCacheGoesToTheTrashAsOneFolder() throws {
    let root = FileManager.default.temporaryDirectory.appending(
      path: "vassoura-go-\(UUID().uuidString)", directoryHint: .isDirectory
    )
    defer { release(root) }
    let mod = try makeModuleCache(in: root)

    var inTrash: NSURL?
    try FileManager.default.trashItem(at: mod, resultingItemURL: &inTrash)
    let trashed = try #require(inTrash as URL?)
    defer { try? FolderRemoval.remove(trashed) }

    #expect(!FileManager.default.fileExists(atPath: mod.path(percentEncoded: false)))
    let moved = trashed.appending(path: "github.com/x/y@v1.0.0/sub/b.go").path(percentEncoded: false)
    #expect(FileManager.default.fileExists(atPath: moved))
  }

  /// Plain removal is refused by the read-only folders, so the cache is unlocked before it is deleted.
  @Test func aReadOnlyModuleCacheIsDeletedForGood() throws {
    let root = FileManager.default.temporaryDirectory.appending(
      path: "vassoura-go-\(UUID().uuidString)", directoryHint: .isDirectory
    )
    defer { release(root) }
    let mod = try makeModuleCache(in: root)
    #expect(throws: (any Error).self) { try FileManager.default.removeItem(at: mod) }

    try FolderRemoval.remove(mod)

    #expect(!FileManager.default.fileExists(atPath: mod.path(percentEncoded: false)))
  }

  @Test func theModuleCacheRuleCoversTheWholeFolder() throws {
    let rule = try #require(RuleEngine.builtInRules().first { $0.id == "go.modcache" })
    #expect(rule.paths == ["~/go/pkg/mod"])
    #expect(rule.risk == .safe)
  }
}
