/// Where the used space of a volume goes, in lines that add up to it.
///
/// Each known line is a number that was read, never estimated. A line that
/// could not be read is `nil` and is shown as unavailable, never as zero. The
/// line `rest` is what is left over: it is never negative and never shared out
/// among the others.
public struct SpaceAccount: Equatable, Sendable {
  /// The bytes in use on the volume (total minus free).
  public let usedBytes: Int64
  /// The folders Vassoura can see, from the last scan.
  public let foldersBytes: Int64
  /// Bytes in the Trash, when it could be read.
  public let trashBytes: Int64?
  /// Bytes macOS can free by itself: important free space minus plain free space.
  public let purgeableBytes: Int64?
  /// Local Time Machine snapshots, when they could be listed.
  public let snapshotCount: Int?
  /// Folders that could not be read, so their size is unknown.
  public let unreadableFolders: Int

  public init(
    usedBytes: Int64, foldersBytes: Int64, trashBytes: Int64?, purgeableBytes: Int64?,
    snapshotCount: Int?, unreadableFolders: Int
  ) {
    self.usedBytes = usedBytes
    self.foldersBytes = foldersBytes
    self.trashBytes = trashBytes
    self.purgeableBytes = purgeableBytes
    self.snapshotCount = snapshotCount
    self.unreadableFolders = unreadableFolders
  }

  /// Bytes used but not in any known line. Zero when the known lines already
  /// add up to more than the used space, as happens when files share blocks.
  public var restBytes: Int64 {
    max(0, usedBytes - foldersBytes - (trashBytes ?? 0) - (purgeableBytes ?? 0))
  }

  /// True when the known lines add up to more than the used space, so that the
  /// rest had to be left at zero.
  public var overlaps: Bool {
    foldersBytes + (trashBytes ?? 0) + (purgeableBytes ?? 0) > usedBytes
  }

  /// The purgeable line is only as good as the two free space figures, so it
  /// is not trusted when they show nothing to free.
  public static func purgeable(importantFree: Int64?, plainFree: Int64?) -> Int64? {
    guard let important = importantFree, let plain = plainFree, important > 0 else { return nil }
    return max(0, important - plain)
  }
}
