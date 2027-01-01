import Foundation
@testable import ScanKit
import Testing

struct SpaceCleanupGapTests {
  private let gigabyte: Int64 = 1_000_000_000
  private let older = Date(timeIntervalSince1970: 1_000_000)
  private let newer = Date(timeIntervalSince1970: 2_000_000)

  @Test func expectedRiseNeedsNoLine() {
    let gap = CleanupSpaceGap.make(
      freedBytes: 5 * gigabyte, freeBefore: 10 * gigabyte, freeAfter: 15 * gigabyte, snapshotDates: [older])
    #expect(gap == .none)
  }

  @Test func smallGapIsNotExplained() {
    let gap = CleanupSpaceGap.make(
      freedBytes: 5 * gigabyte, freeBefore: 10 * gigabyte, freeAfter: 14 * gigabyte + 950_000_000, snapshotDates: nil)
    #expect(gap == .none)
  }

  @Test func gapWithSnapshotsNamesThemAndTheOldest() {
    let gap = CleanupSpaceGap.make(
      freedBytes: 5 * gigabyte, freeBefore: 10 * gigabyte, freeAfter: 11 * gigabyte, snapshotDates: [newer, older])
    #expect(gap == .snapshots(count: 2, oldest: older))
  }

  @Test func gapWithoutEvidenceSaysMacOSMayTakeAWhile() {
    let gap = CleanupSpaceGap.make(
      freedBytes: 5 * gigabyte, freeBefore: 10 * gigabyte, freeAfter: 10 * gigabyte, snapshotDates: [])
    #expect(gap == .mayTakeAWhile)
  }

  @Test func snapshotsThatCannotBeListedAreNotEvidence() {
    let gap = CleanupSpaceGap.make(
      freedBytes: 5 * gigabyte, freeBefore: 10 * gigabyte, freeAfter: 10 * gigabyte, snapshotDates: nil)
    #expect(gap == .mayTakeAWhile)
  }

  @Test func unknownFreeSpaceCannotBeCompared() {
    let gap = CleanupSpaceGap.make(
      freedBytes: 5 * gigabyte, freeBefore: nil, freeAfter: 10 * gigabyte, snapshotDates: [older])
    #expect(gap == .none)
  }

  @Test func nothingFreedNeedsNoLine() {
    let gap = CleanupSpaceGap.make(
      freedBytes: 0, freeBefore: 10 * gigabyte, freeAfter: 10 * gigabyte, snapshotDates: [older])
    #expect(gap == .none)
  }
}
