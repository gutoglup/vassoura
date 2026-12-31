@testable import AppFeature
import Foundation
import ScanKit
import Testing

@Suite("ShortcutAnswers")
struct ShortcutAnswersTests {
  private let day = Date(timeIntervalSince1970: 1_700_000_000)

  private func snapshot(total: Int64, sweepable: Int64?, at date: Date) -> ScanSnapshot {
    ScanSnapshot(
      id: 1, finishedAt: date, root: URL(filePath: "/Users/test", directoryHint: .isDirectory),
      totalBytes: total, sweepableBytes: sweepable
    )
  }

  @Test func saysSoWhenNoScanIsSavedInsteadOfZero() {
    #expect(ShortcutAnswers.sweep([]) == .noScan)
  }

  @Test func givesTheSweepableTotalAndTheDateOfTheNewestScan() {
    let newest = snapshot(total: 900, sweepable: 120, at: day)
    let older = snapshot(total: 800, sweepable: 50, at: day.addingTimeInterval(-86_400))
    #expect(ShortcutAnswers.sweep([newest, older]) == .measured(sweepableBytes: 120, date: day))
  }

  @Test func saysWhenWhatCanBeSweptWasNotMeasured() {
    let newest = snapshot(total: 900, sweepable: nil, at: day)
    #expect(ShortcutAnswers.sweep([newest]) == .notMeasured(totalBytes: 900, date: day))
  }

  @Test func theAvailableActionsAreTheFourReadingOnes() {
    #expect(ShortcutCatalog.actionNames == [
      "GetFreeSpaceIntent", "GetSweepableIntent", "ScanAgainIntent", "OpenSweepIntent",
    ])
    for name in ShortcutCatalog.actionNames {
      let lowered = name.lowercased()
      #expect(!lowered.contains("clean") && !lowered.contains("remove") && !lowered.contains("select"))
    }
  }
}
