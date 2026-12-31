import Foundation
@testable import ScanKit
import Testing

/// Large files are the ones at least `threshold` bytes big. Tests use a small
/// threshold, so the files stay small.
struct LargeFileTests {
  private let threshold: Int64 = 1_000_000
  private let folder = FileManager.default.temporaryDirectory
    .appending(path: "vassoura-large-\(UUID().uuidString)", directoryHint: .isDirectory)
  private var home: URL { folder.appending(path: "home", directoryHint: .isDirectory) }
  private var index: ScanIndex {
    ScanIndex(file: folder.appending(path: "index/index.sqlite"), largeFileThreshold: threshold)
  }
  private let scanned = Date(timeIntervalSinceReferenceDate: 1_000)
  private var later: Date { scanned.addingTimeInterval(60) }

  private func write(_ path: String, _ bytes: Int) throws {
    let url = home.appending(path: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(repeating: 7, count: bytes).write(to: url)
  }

  private func remove(_ path: String) throws {
    try FileManager.default.removeItem(at: home.appending(path: path))
  }

  private func scan() async throws -> ScanResult {
    var request = ScanRequest(root: home)
    request.largeFileThreshold = threshold
    return try await Scanner(request: request) { _ in }.run()
  }

  private func save() async throws {
    try await index.save(try await scan(), finishedAt: scanned, cursor: EventCursor(eventID: 1, volume: "volume"))
  }

  private func update(_ folders: [[String]]) async throws {
    _ = try await index.update(
      FileChanges(folders: Set(folders), subtrees: [], cursor: EventCursor(eventID: 9, volume: "volume")),
      at: later
    )
  }

  private func names(_ files: [IndexedLargeFile]) -> [String] {
    files.map { $0.path.joined(separator: "/") }
  }

  @Test func keepsLargeFilesLargestFirstWithTheirDates() async throws {
    try write("Downloads/movie.mov", 3_000_000)
    try write("Downloads/disk.dmg", 2_000_000)
    try write("Downloads/small.txt", 10)
    try write("Downloads/Archive/old.zip", 1_500_000)
    try await save()

    let files = try await index.largeFiles(under: [])
    #expect(names(files) == ["Downloads/movie.mov", "Downloads/disk.dmg", "Downloads/Archive/old.zip"])
    #expect(files[0].allocatedBytes >= 3_000_000)
    #expect(files[0].lastAccessed != nil)
    #expect(files[0].lastModified != nil)
  }

  @Test func filtersByFolder() async throws {
    try write("Downloads/movie.mov", 3_000_000)
    try write("Downloads/Archive/old.zip", 1_500_000)
    try write("Music/song.wav", 2_000_000)
    try await save()

    let inside = try await index.largeFiles(under: ["Downloads"])
    #expect(names(inside) == ["Downloads/movie.mov", "Downloads/Archive/old.zip"])
    #expect(try await index.largeFiles(under: ["Downloads", "Archive"]).map(\.name) == ["old.zip"])
    #expect(try await index.largeFiles(under: ["Nowhere"]).isEmpty)
  }

  @Test func listsNothingInsideAPackage() async throws {
    try write("Projects/App.app/Contents/Resources/model.bin", 3_000_000)
    try write("Projects/Note.txt", 2_000_000)
    try await save()

    #expect(names(try await index.largeFiles(under: [])) == ["Projects/Note.txt"])
  }

  @Test func countsAHardLinkOnce() async throws {
    try write("Downloads/movie.mov", 3_000_000)
    try FileManager.default.linkItem(
      at: home.appending(path: "Downloads/movie.mov"), to: home.appending(path: "Downloads/copy.mov")
    )
    try await save()

    let files = try await index.largeFiles(under: [])
    #expect(files.count == 1)
  }

  @Test func updateAddsGrowsAndRemovesLargeFiles() async throws {
    try write("Downloads/movie.mov", 3_000_000)
    try write("Downloads/grow.iso", 100)
    try await save()

    try write("Downloads/grow.iso", 2_000_000)
    try write("Downloads/new.dmg", 1_200_000)
    try await update([["Downloads"]])
    #expect(names(try await index.largeFiles(under: [])) == [
      "Downloads/movie.mov", "Downloads/grow.iso", "Downloads/new.dmg",
    ])

    try remove("Downloads/movie.mov")
    try await update([["Downloads"]])
    #expect(names(try await index.largeFiles(under: [])) == ["Downloads/grow.iso", "Downloads/new.dmg"])
  }

  @Test func updateDoesNotListFilesAddedInsideAPackage() async throws {
    try write("Projects/Note.txt", 2_000_000)
    try await save()

    try write("Projects/App.app/Contents/big.bin", 3_000_000)
    try await update([["Projects"], ["Projects", "App.app"]])
    #expect(names(try await index.largeFiles(under: [])) == ["Projects/Note.txt"])
  }

  @Test func anOldSchemaIsIgnoredUntilTheNextScan() async throws {
    try write("Downloads/movie.mov", 3_000_000)
    try await save()
    // Simulate an index written before large files were kept.
    let database = try SQLiteDatabase(path: folder.appending(path: "index/index.sqlite").path(percentEncoded: false))
    try database.execute("PRAGMA user_version = 1")

    #expect(try await index.largeFiles(under: []).isEmpty)
    try await save()
    #expect(names(try await index.largeFiles(under: [])) == ["Downloads/movie.mov"])
  }
}
