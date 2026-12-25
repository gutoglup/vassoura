/// When a cleanup may move the broom.
extension SweepFeature.Run {
  /// Nothing moves while something is deleted for good.
  var showsMotion: Bool {
    !batch.contains { $0.method == .deletePermanently }
  }

  /// Only when space really was freed and nothing failed: what went to the
  /// Trash still takes up space.
  var celebrates: Bool {
    failed.isEmpty && freedBytes > 0
  }
}
