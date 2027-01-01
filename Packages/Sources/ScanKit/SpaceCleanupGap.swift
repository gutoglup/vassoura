import Foundation

/// What the free space shows after a cleanup, against what the cleanup freed.
///
/// A gap is explained only with evidence: local Time Machine snapshots can keep
/// removed files until macOS deletes them. Without evidence, the result only
/// says that macOS may take a while to show the space. A small gap is not
/// worth a line, and nothing is said when the figures can't be compared.
public enum CleanupSpaceGap: Equatable, Sendable {
  /// The free space rose as expected, or the figures can't be compared.
  case none
  /// Local snapshots are listed, so they may hold what was removed.
  case snapshots(count: Int, oldest: Date)
  /// The gap has no evidence: macOS may take a while to show the space.
  case mayTakeAWhile

  /// A gap below this many bytes is never explained.
  public static let minimumGap: Int64 = 100_000_000

  /// `freedBytes` is what the cleanup removed (not what went to the Trash). The
  /// free space is read before and after it. `snapshotDates` is `nil` when the
  /// snapshots could not be listed.
  public static func make(
    freedBytes: Int64, freeBefore: Int64?, freeAfter: Int64?, snapshotDates: [Date]?
  ) -> CleanupSpaceGap {
    guard freedBytes > 0, let before = freeBefore, let after = freeAfter else { return .none }
    let gap = freedBytes - (after - before)
    guard gap > max(minimumGap, freedBytes / 10) else { return .none }
    guard let dates = snapshotDates, let oldest = dates.min() else { return .mayTakeAWhile }
    return .snapshots(count: dates.count, oldest: oldest)
  }
}
