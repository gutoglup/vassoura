import Foundation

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
  /// The date of the oldest local snapshot.
  public let oldestSnapshot: Date?
  /// Folders that could not be read, so their size is unknown.
  public let unreadableFolders: Int
  /// The Trash and snapshots belong to the startup disk only. On other disks
  /// these lines are not offered.
  public let isStartupDisk: Bool

  public init(
    usedBytes: Int64, foldersBytes: Int64, trashBytes: Int64?, purgeableBytes: Int64?,
    snapshotCount: Int?, oldestSnapshot: Date? = nil, unreadableFolders: Int,
    isStartupDisk: Bool = true
  ) {
    self.usedBytes = usedBytes
    self.foldersBytes = foldersBytes
    self.trashBytes = trashBytes
    self.purgeableBytes = purgeableBytes
    self.snapshotCount = snapshotCount
    self.oldestSnapshot = oldestSnapshot
    self.unreadableFolders = unreadableFolders
    self.isStartupDisk = isStartupDisk
  }

  /// The Trash line is offered on the startup disk, where its value may still
  /// be unavailable.
  public var offersTrash: Bool { isStartupDisk }

  /// The snapshot line is left out when there are none, when they could not be
  /// listed (as in the App Store edition), and on other disks.
  public var offersSnapshots: Bool { isStartupDisk && (snapshotCount ?? 0) > 0 }

  /// Builds the account from what was read. `snapshotDates` is `nil` when the
  /// snapshots could not be listed. The purgeable space is the difference of
  /// the two free space figures of the volume, which already includes what the
  /// scan saw as purgeable: it is not counted again among the folders.
  public static func make(
    volume: VolumeSpace, foldersBytes: Int64, trashBytes: Int64?, snapshotDates: [Date]?,
    unreadableFolders: Int
  ) -> SpaceAccount {
    SpaceAccount(
      usedBytes: volume.usedBytes, foldersBytes: foldersBytes,
      trashBytes: volume.isStartupDisk ? trashBytes.map { max(0, $0) } : nil,
      purgeableBytes: purgeable(
        importantFree: volume.importantFreeBytes, plainFree: volume.plainFreeBytes),
      snapshotCount: snapshotDates?.count, oldestSnapshot: snapshotDates?.min(),
      unreadableFolders: max(0, unreadableFolders), isStartupDisk: volume.isStartupDisk)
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
