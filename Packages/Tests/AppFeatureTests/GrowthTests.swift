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

  @Test func aFirstScanHasNothingToCompareWith() {
    let only = [snapshot(1, daysAgo: 0)]
    #expect(ScanBaseline.pick(for: only[0], in: only) == nil)
  }
}
