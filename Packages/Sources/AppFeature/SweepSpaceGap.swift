import ComposableArchitecture
import Foundation
import ScanKit

extension SweepFeature {
  /// Reads the free space after a cleanup, and says what the result shows about
  /// the gap. Nothing is read when nothing was freed (Trash only, or a failure),
  /// for a retry, or when the space was not known before.
  func explainGap(_ run: Run, root: URL?) -> Effect<Action> {
    let freed = run.freedBytes
    guard freed > 0, let root, let before = run.freeBefore else { return .none }
    return .run { [volume, space] send in
      let after = volume.freeBytes(root)
      let isStartup = volume.space(root)?.isStartupDisk ?? false
      let gap = CleanupSpaceGap.make(
        freedBytes: freed, freeBefore: before, freeAfter: after,
        snapshotDates: isStartup ? space.snapshotDates() : nil)
      await send(.cleanupSpaceLoaded(gap))
    }
  }
}
