import Foundation
import Testing

@testable import ScanKit

private let gigabyte: Int64 = 1_000_000_000

@Suite("ScanComparison")
struct ScanComparisonTests {
  @Test func namesTheFolderResponsibleNotEveryFolderAboveIt() {
    let comparison = ScanComparison.between(
      ["Library": 10 * gigabyte, "Library/Developer": 9 * gigabyte, "Library/Developer/DerivedData": 8 * gigabyte],
      ["Library": 24 * gigabyte, "Library/Developer": 23 * gigabyte, "Library/Developer/DerivedData": 22 * gigabyte],
      isUnit: { $0.last == "DerivedData" }
    )
    #expect(comparison.grew.map(\.path) == [["Library", "Developer", "DerivedData"]])
    #expect(comparison.grownBytes == 14 * gigabyte)
    #expect(comparison.shrank.isEmpty)
  }

  @Test func listsAKnownFolderAsAWhole() {
    let comparison = ScanComparison.between(
      ["cache": gigabyte, "cache/one": gigabyte],
      ["cache": 3 * gigabyte, "cache/one": 3 * gigabyte],
      isUnit: { $0 == ["cache"] }
    )
    #expect(comparison.grew.map(\.path) == [["cache"]])
  }

  @Test func listsTheFolderWhenNoSingleFolderInsideExplainsIt() {
    let comparison = ScanComparison.between(
      ["Notes": gigabyte], ["Notes": 2 * gigabyte], isUnit: { _ in false }
    )
    #expect(comparison.grew.map(\.path) == [["Notes"]])
  }

  @Test func skipsSmallChangesAndCountsAMissingFolderAsEmpty() {
    let comparison = ScanComparison.between(
      ["same": gigabyte, "gone": 2 * gigabyte],
      ["same": gigabyte + 99_000_000, "new": gigabyte],
      isUnit: { _ in false }
    )
    #expect(comparison.grew.map(\.path) == [["new"]])
    #expect(comparison.shrank == [FolderChange(path: ["gone"], bytesBefore: 2 * gigabyte, bytesAfter: 0)])
  }
}

@Suite("ScanHistory")
struct ScanHistoryTests {
  private let directory = FileManager.default.temporaryDirectory.appending(path: "history-\(UUID().uuidString)")
  private var file: URL { directory.appending(path: "scan-history.sqlite") }
  private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

  private func result(_ total: Int64) -> ScanResult {
    let root = URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory)
    var home = FolderNode(id: 0, parentID: nil, url: root)
    home.totalBytes = total
    var big = FolderNode(id: 1, parentID: 0, url: root.appending(path: "big"))
    big.totalBytes = total
    var small = FolderNode(id: 2, parentID: 0, url: root.appending(path: "small"))
    small.totalBytes = 5
    return ScanResult(
      root: root, folders: [home, big, small], unreadable: [], totalBytes: total,
      approximateBytes: 0, purgeableBytes: 0, fileCount: 2, duration: .zero
    )
  }

  @Test func keepsEachScanWithItsLargeFolders() async throws {
    let history = ScanHistory(file: file)
    try await history.record(result(gigabyte), finishedAt: start)
    try await history.record(result(3 * gigabyte), finishedAt: start + 60)
    try await history.setSweepable(42, finishedAt: start + 60)

    let scans = try await history.snapshots()
    #expect(scans.map(\.totalBytes) == [3 * gigabyte, gigabyte])
    #expect(scans.map(\.sweepableBytes) == [42, nil])
    #expect(try await history.folders(of: scans[1].id) == ["big": gigabyte])
    let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
    #expect(permissions == 0o600)
  }

  @Test func aScanThatSaysTheSameWithinTheHourTakesItsPlace() async throws {
    let history = ScanHistory(file: file)
    try await history.record(result(gigabyte), finishedAt: start)
    try await history.record(result(gigabyte + 1), finishedAt: start + 60)
    #expect(try await history.snapshots().map(\.finishedAt) == [start + 60])
    try await history.record(result(gigabyte), finishedAt: start + 7200)
    #expect(try await history.snapshots().count == 2)
  }

  @Test func forgetsTheOldestScansPastTheLimit() async throws {
    let history = ScanHistory(file: file, limit: 2)
    for step in 1...3 {
      try await history.record(result(Int64(step) * gigabyte), finishedAt: start + Double(step))
    }
    #expect(try await history.snapshots().map(\.totalBytes) == [3 * gigabyte, 2 * gigabyte])
  }

  @Test func neverDeletesADamagedFile() async throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let contents = Data(String(repeating: "not a database ", count: 200).utf8)
    try contents.write(to: file)
    let history = ScanHistory(file: file)
    await #expect(throws: (any Error).self) { try await history.record(result(gigabyte), finishedAt: start) }
    #expect(try Data(contentsOf: file) == contents)
  }
}
