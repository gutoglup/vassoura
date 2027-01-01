import Foundation
@testable import ScanKit
import Testing

/// Fake values only: no real disk or snapshot is read here.
struct SpaceExplanationTests {
  private func volume(
    total: Int64 = 500, important: Int64 = 100, plain: Int64 = 60, startup: Bool = true
  ) -> VolumeSpace {
    VolumeSpace(
      totalBytes: total, importantFreeBytes: important, plainFreeBytes: plain, isStartupDisk: startup)
  }

  @Test func usedSpaceIsTotalMinusPlainFreeSoPurgeableSpaceIsInIt() {
    // Finder would show 400 used (500 - 100 important free); the raw figure is 440.
    let space = volume(total: 500, important: 100, plain: 60)
    #expect(space.usedBytes == 440)
    let account = SpaceAccount.make(
      volume: space, foldersBytes: 310, trashBytes: 28, snapshotDates: [], unreadableFolders: 0)
    #expect(account.purgeableBytes == 40)
    #expect(account.restBytes == 62)
    #expect(account.foldersBytes + 28 + 40 + account.restBytes == account.usedBytes)
  }

  @Test func linesAddUpToTheUsedSpaceAndNoneIsNegative() {
    let account = SpaceAccount.make(
      volume: volume(), foldersBytes: 200, trashBytes: 10, snapshotDates: nil, unreadableFolders: 3)
    let lines = account.foldersBytes + (account.trashBytes ?? 0) + (account.purgeableBytes ?? 0)
    #expect(account.restBytes >= 0)
    #expect(lines + account.restBytes == account.usedBytes)
  }

  @Test func plainFreeBiggerThanTotalNeverGivesNegativeUse() {
    #expect(volume(total: 100, important: 0, plain: 150).usedBytes == 0)
  }

  @Test func purgeableIsUnavailableOutsideAPFS() {
    // Only APFS reports the important figure; elsewhere it is 0.
    let account = SpaceAccount.make(
      volume: volume(important: 0, plain: 60), foldersBytes: 200, trashBytes: 0,
      snapshotDates: nil, unreadableFolders: 0)
    #expect(account.purgeableBytes == nil)
    #expect(account.restBytes == 240)
  }

  @Test func unavailableTrashIsNilNotZero() {
    let account = SpaceAccount.make(
      volume: volume(), foldersBytes: 200, trashBytes: nil, snapshotDates: nil, unreadableFolders: 0)
    #expect(account.trashBytes == nil)
    #expect(account.offersTrash)
  }

  @Test func noSnapshotsLeavesTheSnapshotLineOut() {
    let none = SpaceAccount.make(
      volume: volume(), foldersBytes: 200, trashBytes: 0, snapshotDates: [], unreadableFolders: 0)
    #expect(!none.offersSnapshots)
    let unlisted = SpaceAccount.make(
      volume: volume(), foldersBytes: 200, trashBytes: 0, snapshotDates: nil, unreadableFolders: 0)
    #expect(unlisted.snapshotCount == nil)
    #expect(!unlisted.offersSnapshots)
  }

  @Test func snapshotsShowHowManyAndTheOldest() {
    let old = Date(timeIntervalSince1970: 1_000)
    let new = Date(timeIntervalSince1970: 2_000)
    let account = SpaceAccount.make(
      volume: volume(), foldersBytes: 200, trashBytes: 0, snapshotDates: [new, old],
      unreadableFolders: 0)
    #expect(account.snapshotCount == 2)
    #expect(account.oldestSnapshot == old)
    #expect(account.offersSnapshots)
  }

  @Test func limitedAccessCountsFoldersButGivesNoSize() {
    let account = SpaceAccount.make(
      volume: volume(), foldersBytes: 200, trashBytes: 0, snapshotDates: nil, unreadableFolders: 12)
    #expect(account.unreadableFolders == 12)
    // Unreadable folders have no size, so they take nothing out of the rest: 440 - 200 - 40.
    #expect(account.restBytes == 200)
  }

  @Test func clonesThatMakeFoldersAddUpToMoreThanTheDiskLeaveRestAtZero() {
    let account = SpaceAccount.make(
      volume: volume(total: 500, important: 100, plain: 300), foldersBytes: 350, trashBytes: 20,
      snapshotDates: nil, unreadableFolders: 0)
    #expect(account.usedBytes == 200)
    #expect(account.overlaps)
    #expect(account.restBytes == 0)
  }

  @Test func externalDiskOffersNoTrashNorSnapshots() {
    let account = SpaceAccount.make(
      volume: volume(startup: false), foldersBytes: 200, trashBytes: 50,
      snapshotDates: [Date(timeIntervalSince1970: 1_000)], unreadableFolders: 0)
    #expect(account.trashBytes == nil)
    #expect(!account.offersTrash)
    #expect(!account.offersSnapshots)
  }

  @Test func parsesSnapshotDatesAndSkipsOtherLines() {
    let output = """
      Snapshot dates for disk /:
      2026-12-30-101500
      2026-12-31-090000
      not a date
      """
    let dates = SpaceReader.parseSnapshotDates(output)
    #expect(dates.count == 2)
    #expect(dates[0] < dates[1])
  }

  @Test func noSnapshotLinesParseToNothing() {
    #expect(SpaceReader.parseSnapshotDates("No local snapshots found for disk /\n").isEmpty)
  }
}
