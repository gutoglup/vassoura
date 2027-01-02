import Foundation
@testable import ScanKit
import Testing

struct ScanIndexTests {
  private let folder = FileManager.default.temporaryDirectory
    .appending(path: "vassoura-index-\(UUID().uuidString)", directoryHint: .isDirectory)
  private var file: URL { folder.appending(path: "index.sqlite") }

  private func result(_ children: [(String, Int64)]) -> ScanResult {
    let root = URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory)
    var folders = [FolderNode(id: 0, parentID: nil, name: root.lastPathComponent)]
    for (offset, child) in children.enumerated() {
      var node = FolderNode(id: offset + 1, parentID: 0, name: child.0)
      node.totalBytes = child.1
      node.lastModified = Date(timeIntervalSinceReferenceDate: 1_000)
      folders.append(node)
    }
    return ScanResult(
      root: root,
      folders: folders,
      unreadable: [],
      totalBytes: children.reduce(0) { $0 + $1.1 },
      approximateBytes: 0,
      purgeableBytes: 0,
      fileCount: children.count,
      duration: .zero
    )
  }

  private func cleanUp() {
    try? FileManager.default.removeItem(at: folder)
  }

  @Test func hasNothingBeforeTheFirstScan() async throws {
    defer { cleanUp() }
    #expect(try await ScanIndex(file: file).load() == nil)
  }

  @Test func aNewInstanceReadsTheScanLargestFirst() async throws {
    defer { cleanUp() }
    let finished = Date(timeIntervalSinceReferenceDate: 5_000)
    try await ScanIndex(file: file).save(result([("small", 10), ("Bibliotéca 'x'", 90)]), finishedAt: finished)

    let scan = try #require(try await ScanIndex(file: file).load())
    #expect(scan.finishedAt == finished)
    #expect(scan.totalBytes == 100)
    #expect(scan.folders.map(\.name) == ["Bibliotéca 'x'", "small"])
    #expect(scan.folders.first?.lastModified == Date(timeIntervalSinceReferenceDate: 1_000))
    #expect(scan.folders.first?.lastAccessed == nil)
  }

  @Test func searchesEveryLevelAndRespectsTakeAndSkip() async throws {
    defer { cleanUp() }
    let root = URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory)
    func node(_ id: Int, _ parent: Int?, _ path: String, _ bytes: Int64) -> FolderNode {
      var node = FolderNode(id: id, parentID: parent, name: root.appending(path: path).lastPathComponent)
      node.totalBytes = bytes
      return node
    }
    let tree = ScanResult(
      root: root,
      folders: [
        FolderNode(id: 0, parentID: nil, name: root.lastPathComponent),
        node(1, 0, "a", 30), node(2, 1, "a/cache", 20), node(3, 2, "a/cache/cache", 5),
        node(4, 0, "private", 10), node(5, 4, "private/cache", 10),
      ],
      unreadable: [], totalBytes: 40, approximateBytes: 0, purgeableBytes: 0, fileCount: 0, duration: .zero
    )
    let index = ScanIndex(file: file)
    try await index.save(tree, finishedAt: .now)

    let found = try await index.find { path in
      switch path.last {
      case "cache": .take
      case "private": .skip
      default: .descend
      }
    }

    #expect(found.map(\.path) == [["a", "cache"]])
    #expect(found.first?.totalBytes == 20)

    let inside = try await index.find { path in
      switch path.last {
      case "cache": .takeAndDescend
      case "private": .skip
      default: .descend
      }
    }

    #expect(inside.map(\.path) == [["a", "cache"], ["a", "cache", "cache"]])
  }

  @Test func aSearchWithNoMatchReadsEveryFolderAndFindsNothing() async throws {
    defer { cleanUp() }
    let index = ScanIndex(file: file)
    try await index.save(deepTree(depth: 3), finishedAt: .now)

    let visited = Counter()
    let found = try await index.find { _ in
      visited.value += 1
      return .descend
    }

    #expect(found.isEmpty)
    #expect(visited.value == 3)
  }

  @Test func aCancelledSearchStopsAtTheNextFolder() async throws {
    defer { cleanUp() }
    let index = ScanIndex(file: file)
    try await index.save(deepTree(depth: 3), finishedAt: .now)

    let visited = Counter()
    let search = Task {
      try await index.find { _ in
        visited.value += 1
        withUnsafeCurrentTask { $0?.cancel() }
        return .descend
      }
    }

    await #expect(throws: CancellationError.self) { try await search.value }
    #expect(visited.value == 1)
  }

  private final class Counter: @unchecked Sendable {
    var value = 0
  }

  /// A single chain of folders, `depth` long, under the root.
  private func deepTree(depth: Int) -> ScanResult {
    let root = URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory)
    var folders = [FolderNode(id: 0, parentID: nil, name: root.lastPathComponent)]
    for level in 1...depth {
      folders.append(FolderNode(id: level, parentID: level - 1, name: "level\(level)"))
    }
    return ScanResult(
      root: root, folders: folders, unreadable: [],
      totalBytes: 0, approximateBytes: 0, purgeableBytes: 0, fileCount: 0, duration: .zero
    )
  }

  @Test func readsOneLevelByPath() async throws {
    defer { cleanUp() }
    let root = URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory)
    var parent = FolderNode(id: 1, parentID: 0, name: "a")
    parent.totalBytes = 5
    let child = FolderNode(id: 2, parentID: 1, name: "b")
    let nested = ScanResult(
      root: root,
      folders: [FolderNode(id: 0, parentID: nil, name: root.lastPathComponent), parent, child],
      unreadable: [],
      totalBytes: 5, approximateBytes: 0, purgeableBytes: 0, fileCount: 0, duration: .zero
    )
    let index = ScanIndex(file: file)
    try await index.save(nested, finishedAt: .now)

    #expect(try await index.load()?.folders.map(\.childCount) == [1])
    #expect(try await index.children(of: ["a"]).map(\.name) == ["b"])
    #expect(try await index.children(of: ["missing"]).isEmpty)
  }

  @Test func aNewScanReplacesThePreviousOne() async throws {
    defer { cleanUp() }
    let index = ScanIndex(file: file)
    try await index.save(result([("old", 1)]), finishedAt: .distantPast)
    try await index.save(result([("new", 2)]), finishedAt: .now)
    #expect(try await index.load()?.folders.map(\.name) == ["new"])
  }

  @Test func rebuildsADamagedFile() async throws {
    defer { cleanUp() }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(repeating: 0x7A, count: 4096).write(to: file)

    let index = ScanIndex(file: file)
    try await index.save(result([("a", 1)]), finishedAt: .now)
    #expect(try await index.load()?.folders.map(\.name) == ["a"])
  }

  @Test func aReadDuringAWriteWaitsForIt() async throws {
    defer { cleanUp() }
    let index = ScanIndex(file: file)
    try await index.save(result([("a", 1)]), finishedAt: .now)

    // The lock a writer holds while it puts its changes in the file.
    let writer = try SQLiteDatabase(path: file.path(percentEncoded: false))
    try writer.execute("BEGIN EXCLUSIVE")
    try writer.execute("UPDATE folder SET name = 'b' WHERE id = 1")
    async let scan = index.load()
    try await Task.sleep(for: .milliseconds(300))
    try writer.execute("COMMIT")

    #expect(try await scan?.folders.map(\.name) == ["b"])
  }

  @Test func aWriteDuringAReadWaitsForIt() async throws {
    defer { cleanUp() }
    let index = ScanIndex(file: file)
    try await index.save(result([("old", 1)]), finishedAt: .distantPast)

    // A transaction keeps the read lock until it ends.
    let reader = try SQLiteDatabase(path: file.path(percentEncoded: false))
    try reader.execute("BEGIN")
    _ = try reader.integer("SELECT COUNT(*) FROM folder")
    async let saved: Void = index.save(result([("new", 2)]), finishedAt: .now)
    try await Task.sleep(for: .milliseconds(300))
    try reader.execute("COMMIT")

    try await saved
    #expect(try await index.load()?.folders.map(\.name) == ["new"])
  }

  @Test func ignoresAFileFromAnotherSchemaVersion() async throws {
    defer { cleanUp() }
    let index = ScanIndex(file: file)
    try await index.save(result([("a", 1)]), finishedAt: .now)
    try SQLiteDatabase(path: file.path(percentEncoded: false)).execute("PRAGMA user_version = 99")
    #expect(try await index.load() == nil)
  }

  @Test func keepsTheFilePrivate() async throws {
    defer { cleanUp() }
    try await ScanIndex(file: file).save(result([]), finishedAt: .now)
    let attributes = try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
    #expect(attributes[.posixPermissions] as? Int == 0o600)
  }
}
