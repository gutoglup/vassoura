import AlertKit
import AppFeature
import Foundation
import ScanKit
import Testing

@Suite("What grew since last week")
struct GrowthTests {
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  let root = URL(filePath: "/tmp/home", directoryHint: .isDirectory)

  private func snapshot(_ id: Int64, daysAgo: Double) -> ScanSnapshot {
    ScanSnapshot(
      id: id, finishedAt: now.addingTimeInterval(-daysAgo * 86_400), root: root, totalBytes: 0, access: .granted
    )
  }

  private func growth(latestDaysAgo: Double, grew: [FolderChange]) -> ScanGrowth {
    let latest = snapshot(2, daysAgo: latestDaysAgo)
    let baseline = snapshot(1, daysAgo: latestDaysAgo + 7)
    return ScanGrowth(latest: latest, baseline: baseline, comparison: ScanComparison(grew: grew, shrank: []))
  }

  private let caches = FolderChange(path: ["Library", "Caches"], bytesBefore: 0, bytesAfter: 5_000_000_000)

  @Test func aRecentScanNamesTheBiggestGrownFolder() {
    #expect(growth(latestDaysAgo: 0, grew: [caches]).recentCause(now: now)?.path == caches.path)
  }

  @Test func anOldScanNamesNoCause() {
    let old = growth(latestDaysAgo: 0, grew: [caches])
    #expect(old.recentCause(now: now.addingTimeInterval(3 * 86_400)) == nil)
  }

  @Test func nothingGrownNamesNoCause() {
    #expect(growth(latestDaysAgo: 0, grew: []).recentCause(now: now) == nil)
  }

  @Test func theLowSpaceAlertNamesTheCauseAndItsDate() {
    let since = now.addingTimeInterval(-7 * 86_400)
    let alert = LowSpaceAlert(
      freeBytes: 1_000_000_000, limitGB: 20,
      cause: .init(folderName: "Caches", grownBytes: 5_000_000_000, since: since)
    )
    #expect(alert.body.contains("Caches"))
    #expect(alert.body.contains(since.formatted(date: .abbreviated, time: .omitted)))
  }

  @Test func theLowSpaceAlertWithoutACauseNamesNoFolder() {
    let alert = LowSpaceAlert(freeBytes: 1_000_000_000, limitGB: 20)
    #expect(!alert.body.contains("Caches"))
  }

  @Test func aFirstScanHasNothingToCompareWith() {
    let only = [snapshot(1, daysAgo: 0)]
    #expect(ScanBaseline.pick(for: only[0], in: only) == nil)
  }
}
