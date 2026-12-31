import Foundation

/// Picks the earlier scan to compare the latest one with: the scan of the same
/// folder closest to a week before it.
public enum ScanBaseline {
  public static let week: TimeInterval = 7 * 24 * 3600

  /// `nil` when there is no earlier scan of the same folder. When the history
  /// doesn't reach back a week, the oldest one is used, and its date says so.
  public static func pick(for latest: ScanSnapshot, in scans: [ScanSnapshot]) -> ScanSnapshot? {
    let earlier = scans.filter {
      $0.root.path(percentEncoded: false) == latest.root.path(percentEncoded: false)
        && $0.finishedAt < latest.finishedAt
    }
    guard let oldest = earlier.min(by: { $0.finishedAt < $1.finishedAt }) else { return nil }
    let target = latest.finishedAt.addingTimeInterval(-week)
    guard oldest.finishedAt <= target else { return oldest }
    return earlier.min {
      abs($0.finishedAt.timeIntervalSince(target)) < abs($1.finishedAt.timeIntervalSince(target))
    }
  }
}
