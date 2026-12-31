@testable import ScanKit
import Testing

struct SpaceAccountTests {
  private func account(
    used: Int64 = 400, folders: Int64 = 310, trash: Int64? = nil, purgeable: Int64? = nil
  ) -> SpaceAccount {
    SpaceAccount(
      usedBytes: used, foldersBytes: folders, trashBytes: trash, purgeableBytes: purgeable,
      snapshotCount: nil, unreadableFolders: 0)
  }

  @Test func restIsWhatTheKnownLinesDoNotCover() {
    let space = account(used: 400, folders: 310, trash: 28, purgeable: 22)
    #expect(space.restBytes == 40)
    #expect(!space.overlaps)
  }

  @Test func unknownLinesAreLeftOutOfTheRest() {
    let space = account(used: 400, folders: 310, trash: nil, purgeable: nil)
    #expect(space.restBytes == 90)
  }

  @Test func restIsNeverNegative() {
    // Clones make the folders add up to more than the disk uses.
    let space = account(used: 300, folders: 310, trash: 5, purgeable: nil)
    #expect(space.restBytes == 0)
    #expect(space.overlaps)
  }

  @Test func purgeableIsTheGapBetweenTheTwoFreeFigures() {
    #expect(SpaceAccount.purgeable(importantFree: 120, plainFree: 100) == 20)
    #expect(SpaceAccount.purgeable(importantFree: 100, plainFree: 120) == 0)
  }

  @Test func purgeableIsUnknownWithoutTheImportantFigure() {
    #expect(SpaceAccount.purgeable(importantFree: 0, plainFree: 100) == nil)
    #expect(SpaceAccount.purgeable(importantFree: nil, plainFree: 100) == nil)
  }
}
