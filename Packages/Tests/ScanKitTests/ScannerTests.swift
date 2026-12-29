import Foundation
@testable import ScanKit
import Testing

/// Builds fake trees in a temporary folder.
private struct Sandbox: ~Copyable {
  let root: URL

  init() throws {
    root = FileManager.default.temporaryDirectory
      .appending(path: "vassoura-scan-\(UUID().uuidString)", directoryHint: .isDirectory)
      .resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  }

  deinit {
    // Restore permissions so the cleanup below can work.
    if let items = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) {
      for case let url as URL in items {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
      }
    }
    try? FileManager.default.removeItem(at: root)
  }

  func folder(_ path: String) throws {
    try FileManager.default.createDirectory(
      at: root.appending(path: path), withIntermediateDirectories: true
    )
  }

  /// Writes `bytes` of incompressible-enough data (a multiple of 4096 on disk).
  func file(_ path: String, bytes: Int = 8192) throws {
    let url = root.appending(path: path)
    try Data(repeating: 0x61, count: bytes).write(to: url)
  }

  func scan(crossesVolumes: Bool = false) async throws -> ScanResult {
    try await Scanner(request: ScanRequest(root: root, crossesVolumes: crossesVolumes)) { _ in }.run()
  }
}

private func node(_ name: String, in result: ScanResult) throws -> FolderNode {
  try #require(result.folders.first { $0.name == name })
}

struct ScannerTests {
  /// Folders keep only their name; the URL is rebuilt from the parents.
  @Test func rebuildsTheURLOfEveryFolder() {
    let root = URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory)
    let folders = [
      FolderNode(id: 0, parentID: nil, name: "fake-home"),
      FolderNode(id: 1, parentID: 0, name: "Application Support"),
      FolderNode(id: 2, parentID: 1, name: "50% #1?"),
    ]
    let child = root.appending(path: "Application Support", directoryHint: .isDirectory)
    #expect(folders.url(of: 0, root: root) == root)
    #expect(folders.url(of: 2, root: root) == child.appending(path: "50% #1?", directoryHint: .isDirectory))
  }

  @Test func sumsAllocatedSizesAndRollsUpToParents() async throws {
    let box = try Sandbox()
    try box.folder("a/b")
    try box.file("a/one.bin", bytes: 8192)
    try box.file("a/b/two.bin", bytes: 4096)
    let result = try await box.scan()

    #expect(try node("b", in: result).ownBytes == 4096)
    #expect(try node("a", in: result).ownBytes == 8192)
    #expect(try node("a", in: result).totalBytes == 12288)
    #expect(result.totalBytes == 12288)
    #expect(result.fileCount == 2)
    #expect(result.isComplete)
    #expect(result.rootNode?.childIDs.count == 1)
  }

  @Test func countsHardLinksOnce() async throws {
    let box = try Sandbox()
    try box.file("original.bin", bytes: 8192)
    try FileManager.default.linkItem(
      at: box.root.appending(path: "original.bin"), to: box.root.appending(path: "link.bin")
    )
    let result = try await box.scan()

    #expect(result.totalBytes == 8192)
    #expect(result.fileCount == 2)
  }

  @Test func neverFollowsSymlinks() async throws {
    let box = try Sandbox()
    try box.folder("real")
    try box.file("real/big.bin", bytes: 16384)
    try FileManager.default.createSymbolicLink(
      at: box.root.appending(path: "alias"), withDestinationURL: box.root.appending(path: "real")
    )
    let result = try await box.scan()

    #expect(result.totalBytes == 16384) // not doubled
    #expect(result.folders.count == 2) // root + real, `alias` is not a folder
  }

  @Test func symlinkLoopDoesNotHang() async throws {
    let box = try Sandbox()
    try box.folder("loop")
    try FileManager.default.createSymbolicLink(
      at: box.root.appending(path: "loop/back"), withDestinationURL: box.root
    )
    let result = try await box.scan()
    #expect(result.folders.count == 2)
  }

  @Test func reportsUnreadableFolders() async throws {
    let box = try Sandbox()
    try box.folder("open")
    try box.folder("locked")
    try box.file("open/ok.bin", bytes: 4096)
    try box.file("locked/hidden.bin", bytes: 4096)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o000], ofItemAtPath: box.root.appending(path: "locked").path
    )
    let result = try await box.scan()

    #expect(result.isComplete == false)
    #expect(result.unreadable.map(\.url.lastPathComponent) == ["locked"])
    #expect(result.unreadable.first?.reason == .permissionDenied)
    #expect(result.totalBytes == 4096) // the readable part is still reported
  }

  @Test func failsWhenTheRootCannotBeRead() async throws {
    let box = try Sandbox()
    let missing = box.root.appending(path: "nope")
    await #expect(throws: ScanError.self) {
      try await Scanner(request: ScanRequest(root: missing)) { _ in }.run()
    }
  }

  @Test func tracksNewestModificationAndAccess() async throws {
    let box = try Sandbox()
    try box.folder("p")
    try box.file("p/old.bin")
    try box.file("p/new.bin")
    let old = Date(timeIntervalSince1970: 1_000_000_000)
    try FileManager.default.setAttributes(
      [.modificationDate: old], ofItemAtPath: box.root.appending(path: "p/old.bin").path
    )
    let result = try await box.scan()
    let modified = try #require(try node("p", in: result).lastModified)
    #expect(modified > old.addingTimeInterval(1000))
    #expect(result.rootNode?.lastAccessed != nil)
  }

  @Test func marksClonedFilesAsApproximate() async throws {
    let box = try Sandbox()
    try box.file("src.bin", bytes: 65536)
    // `cp -c` makes an APFS clone; skip quietly on a volume that cannot.
    let process = Process()
    process.executableURL = URL(filePath: "/bin/cp")
    process.arguments = ["-c", box.root.appending(path: "src.bin").path, box.root.appending(path: "clone.bin").path]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { return }

    let result = try await box.scan()
    #expect(result.approximateBytes > 0)
    #expect(result.approximateBytes <= result.totalBytes)
  }

  @Test func cancellationStopsTheScan() async throws {
    let box = try Sandbox()
    for index in 0..<200 { try box.folder("d\(index)/x") }
    let task = Task { try await box.scan() }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  @Test func aLargeScanLeavesTheMainActorFree() async throws {
    let box = try Sandbox()
    for top in 0..<40 {
      for sub in 0..<25 {
        try box.folder("t\(top)/s\(sub)")
        try box.file("t\(top)/s\(sub)/f.bin", bytes: 4096)
      }
    }
    let ticks = TickCounter()
    let ticker = Task { @MainActor in
      while !Task.isCancelled {
        ticks.increment()
        try? await Task.sleep(for: .milliseconds(5))
      }
    }
    let result = try await box.scan()
    ticker.cancel()

    let expectedFolders = 1 + 40 + 40 * 25
    let expectedBytes: Int64 = 40 * 25 * 4096
    #expect(result.folders.count == expectedFolders)
    #expect(result.totalBytes == expectedBytes)
    // The main actor kept ticking while the scan ran.
    #expect(ticks.value > 0)
  }
}

private final class TickCounter: @unchecked Sendable {
  private let lock = NSLock()
  private var count = 0
  var value: Int { lock.withLock { count } }
  func increment() { lock.withLock { count += 1 } }
}
