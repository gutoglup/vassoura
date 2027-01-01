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
    var home = FolderNode(id: 0, parentID: nil, name: root.lastPathComponent)
    home.totalBytes = total
    var big = FolderNode(id: 1, parentID: 0, name: "big")
    big.totalBytes = total
    var small = FolderNode(id: 2, parentID: 0, name: "small")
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

  @Test func keepsTheAccessOfEachScan() async throws {
    let history = ScanHistory(file: file)
    try await history.record(result(gigabyte), finishedAt: start, access: .limited)
    // Same size, within the hour, but with other access: both are kept.
    try await history.record(result(gigabyte), finishedAt: start + 60, access: .granted)
    #expect(try await history.snapshots().map(\.access) == [.granted, .limited])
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
    let history = ScanHistory(file: file, limit: 2, dailyDays: 0)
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

@Suite("ScanRetention and ScanBaseline")
struct ScanRetentionTests {
  private let day: TimeInterval = 86_400
  private let now = Date(timeIntervalSinceReferenceDate: 10_000_000)
  private var utc: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
    return calendar
  }

  private func scan(
    _ id: Int64, _ root: String = "/tmp/home", daysAgo: Double, hours: Double = 0, access: ScanAccess = .granted
  ) -> ScanSnapshot {
    ScanSnapshot(
      id: id, finishedAt: now.addingTimeInterval(-daysAgo * day - hours * 3600),
      root: URL(filePath: root, directoryHint: .isDirectory), totalBytes: 0, access: access
    )
  }

  @Test func keepsOneScanPerDayPastTheRecentLimit() {
    // Two recent scans, then three older ones on two days, and one from long ago.
    let scans = [
      scan(1, daysAgo: 0), scan(2, daysAgo: 0.1),
      scan(3, daysAgo: 5, hours: 1), scan(4, daysAgo: 5, hours: 3), scan(5, daysAgo: 6),
      scan(6, daysAgo: 200),
    ]
    let forgotten = ScanRetention.forgotten(scans, limit: 2, days: 90, now: now, calendar: utc)
    #expect(Set(forgotten) == [4, 6])
  }

  @Test func keepsTheDailyScanOfEachFolderSeparately() {
    let scans = [scan(1, daysAgo: 0), scan(2, daysAgo: 3, hours: 1), scan(3, "/tmp/other", daysAgo: 3, hours: 1)]
    #expect(ScanRetention.forgotten(scans, limit: 1, days: 90, now: now, calendar: utc).isEmpty)
  }

  @Test func baselineIsTheScanClosestToAWeekBefore() {
    let scans = [scan(1, daysAgo: 0), scan(2, daysAgo: 5), scan(3, daysAgo: 7.5), scan(4, daysAgo: 30)]
    #expect(ScanBaseline.pick(for: scans[0], in: scans)?.id == 3)
  }

  @Test func baselineIsTheOldestScanWhenHistoryIsShort() {
    let scans = [scan(1, daysAgo: 0), scan(2, daysAgo: 2), scan(3, daysAgo: 1)]
    #expect(ScanBaseline.pick(for: scans[0], in: scans)?.id == 2)
  }

  @Test func baselineNeedsTheSameAccess() {
    var limited = scan(2, daysAgo: 7)
    limited = ScanSnapshot(
      id: 2, finishedAt: limited.finishedAt, root: limited.root, totalBytes: 0, access: .limited
    )
    let granted = ScanSnapshot(
      id: 1, finishedAt: now, root: limited.root, totalBytes: 0, access: .granted
    )
    #expect(ScanBaseline.pick(for: granted, in: [granted, limited]) == nil)
    let sameAccess = ScanSnapshot(
      id: 3, finishedAt: now.addingTimeInterval(-7 * day), root: limited.root, totalBytes: 0,
      access: .granted
    )
    #expect(ScanBaseline.pick(for: granted, in: [granted, limited, sameAccess])?.id == 3)
  }

  @Test func unknownAccessIsNeverCompared() {
    let scans = [scan(1, daysAgo: 0, access: .unknown), scan(2, daysAgo: 7, access: .unknown)]
    #expect(ScanBaseline.pick(for: scans[0], in: scans) == nil)
  }

  @Test func baselineIgnoresOtherFoldersAndNeedsAnEarlierScan() {
    let scans = [scan(1, daysAgo: 0), scan(2, "/tmp/other", daysAgo: 8)]
    #expect(ScanBaseline.pick(for: scans[0], in: scans) == nil)
  }
}
