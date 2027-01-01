@testable import AppFeature
import CleanKit
import ComposableArchitecture
import Foundation
import ScanKit
import Testing

/// What the result of a cleanup says when the free space rose less than it freed.
@MainActor
@Suite("SweepFeature gap")
struct SweepGapTests {
  private let helpers = SweepFeatureTests()

  /// A cleanup that freed 5 GB while the free space stayed the same.
  private func result(snapshots: [Date]?, startup: Bool = true) async -> SweepFeature.Run? {
    let store = await helpers.store(helpers.usual) {
      $0.volume.space = { _ in
        VolumeSpace(
          totalBytes: 500_000_000_000, importantFreeBytes: 1, plainFreeBytes: 1, isStartupDisk: startup)
      }
      $0.space.snapshotDates = { snapshots }
    }
    store.exhaustivity = .off
    store.dependencies.cleaner.clean = { items in
      AsyncStream { continuation in
        for item in items {
          continuation.yield(CleanOutcome(item: item, freedBytes: 5_000_000_000))
        }
        continuation.finish()
      }
    }
    await store.send(.freeSpaceLoaded(1_000)) { $0.freeBytes = 1_000 }
    await store.send(.methodChosen(helpers.derived, .deletePermanently))
    await store.send(.reviewTapped)
    await store.send(.confirmTapped)
    await store.receive(\.delegate.cleaned)
    await store.receive(\.cleanupSpaceLoaded)
    guard case let .result(run) = store.state.phase else {
      return nil
    }
    return run
  }

  @Test func resultExplainsAGapWithSnapshots() async {
    let oldest = Date(timeIntervalSince1970: 1_000_000)
    let run = await result(snapshots: [oldest, Date(timeIntervalSince1970: 2_000_000)])
    #expect(run?.spaceGap == .snapshots(count: 2, oldest: oldest))
  }

  @Test func resultSaysMacOSMayTakeAWhileWithoutEvidence() async {
    let run = await result(snapshots: [])
    #expect(run?.spaceGap == .mayTakeAWhile)
  }

  @Test func resultOnAnotherDiskReadsNoSnapshots() async {
    let run = await result(snapshots: [Date()], startup: false)
    #expect(run?.spaceGap == .mayTakeAWhile)
  }
}
