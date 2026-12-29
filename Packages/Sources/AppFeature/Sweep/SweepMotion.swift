import Foundation

/// When a cleanup may move the broom, and what else shows it is at work.
extension SweepFeature.Run {
  /// The broom doesn't move while something is deleted for good.
  var showsMotion: Bool {
    !batch.contains { $0.method == .deletePermanently }
  }

  /// For how long the current item has been at work, as "1:05". The bar only
  /// advances when an item ends: this keeps changing in between.
  func elapsed(at now: Date) -> String {
    Duration.seconds(max(0, now.timeIntervalSince(currentStarted)))
      .formatted(.time(pattern: .minuteSecond))
  }

  /// Only when space really was freed and nothing failed: what went to the
  /// Trash still takes up space.
  var celebrates: Bool {
    failed.isEmpty && freedBytes > 0
  }
}
