import Foundation
import Testing

@testable import ScanKit

@Suite("WidgetSummary")
struct WidgetSummaryTests {
  private func temporaryFile() -> URL {
    FileManager.default.temporaryDirectory
      .appending(path: "widget-summary-\(UUID().uuidString).json")
  }

  @Test func roundTripsTheNumbersAndTheDate() throws {
    let url = temporaryFile()
    defer { try? FileManager.default.removeItem(at: url) }
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let summary = WidgetSummary(freeBytes: 42_000_000_000, sweepableBytes: 7_000_000_000, scanDate: date)

    try WidgetSummaryFile.write(summary, to: url)

    #expect(WidgetSummaryFile.read(from: url) == summary)
  }

  @Test func keepsAnUnmeasuredScanWithoutASweepableTotal() throws {
    let url = temporaryFile()
    defer { try? FileManager.default.removeItem(at: url) }
    let summary = WidgetSummary(freeBytes: 1, sweepableBytes: nil, scanDate: nil)

    try WidgetSummaryFile.write(summary, to: url)

    #expect(WidgetSummaryFile.read(from: url) == summary)
  }

  @Test func holdsOnlyNumbersAndDates() throws {
    let url = temporaryFile()
    defer { try? FileManager.default.removeItem(at: url) }
    let summary = WidgetSummary(freeBytes: 1, sweepableBytes: 2, scanDate: .now, limitGB: 20)

    try WidgetSummaryFile.write(summary, to: url)

    let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
    #expect(Set((object ?? [:]).keys) == ["freeBytes", "sweepableBytes", "scanDate", "limitGB"])
    #expect(object?.values.allSatisfy { !($0 is String) } == true)
  }

  @Test func readsNothingWhenThereIsNoFile() {
    #expect(WidgetSummaryFile.read(from: temporaryFile()) == nil)
  }

  @Test func readsNothingFromAFileThatIsNotASummary() throws {
    let url = temporaryFile()
    defer { try? FileManager.default.removeItem(at: url) }
    try Data("not json".utf8).write(to: url)

    #expect(WidgetSummaryFile.read(from: url) == nil)
  }

  @Test func afterAMeasureCarriesTheSameFiguresAndDate() {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let summary = WidgetSummary.measured(freeBytes: 5, sweepableBytes: 3, scanDate: date, limitGB: 20)
    #expect(summary == WidgetSummary(freeBytes: 5, sweepableBytes: 3, scanDate: date, limitGB: 20))
  }

  @Test func afterACleanupDropsTheOldMeasure() {
    let expected = WidgetSummary(freeBytes: 9, sweepableBytes: nil, scanDate: nil, limitGB: 10)
    #expect(WidgetSummary.afterCleanup(freeBytes: 9, limitGB: 10) == expected)
  }
}
