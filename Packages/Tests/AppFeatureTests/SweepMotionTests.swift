@testable import AppFeature
import CleanKit
import Foundation
import RulesKit
import Testing

struct SweepMotionTests {
  private func planned(_ method: CleanMethod) -> SweepFeature.Planned {
    SweepFeature.Planned(
      item: SweepFeature.Item(
        path: ["DerivedData"], url: URL(filePath: "/tmp/fake-home/DerivedData"), sizeInBytes: 10,
        verdict: FolderVerdict(status: .canSweep, explanation: "A test folder."), project: nil
      ),
      method: method
    )
  }

  private func run(freed: Int64 = 0, trashed: Int64 = 0, refusal: CleanRefusal? = nil) -> SweepFeature.Run {
    let planned = planned(.trash)
    var run = SweepFeature.Run(batch: [planned])
    run.reports = [SweepFeature.Report(
      planned: planned,
      outcome: CleanOutcome(item: planned.cleanItem, freedBytes: freed, trashedBytes: trashed, refusal: refusal)
    )]
    return run
  }

  @Test func celebratesOnlySpaceReallyFreed() {
    #expect(run(freed: 10).celebrates)
    #expect(!run(trashed: 10).celebrates)
    #expect(!run(freed: 10, refusal: .protected).celebrates)
  }

  @Test func holdsStillWhileSomethingIsDeletedForGood() {
    #expect(SweepFeature.Run(batch: [planned(.trash), planned(.officialCommand)]).showsMotion)
    #expect(!SweepFeature.Run(batch: [planned(.trash), planned(.deletePermanently)]).showsMotion)
  }
}
