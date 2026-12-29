@testable import AppFeature
import Foundation
import ScanKit
import Testing

@MainActor
@Suite("Menu commands")
struct AppCommandsTests {
  private let scan = IndexedScan(
    root: URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory),
    finishedAt: Date(timeIntervalSinceReferenceDate: 0),
    totalBytes: 0, unreadableCount: 0, folders: []
  )

  private var scanned: AppFeature.State {
    var state = AppFeature.State()
    state.lastScan = scan
    return state
  }

  @Test func scanAgainNeedsAnEarlierScan() {
    #expect(!AppFeature.State().canScanAgain)
    #expect(scanned.canScanAgain)
  }

  @Test func scanAgainWaitsForWhatIsRunning() {
    var scanning = scanned
    scanning.isScanning = true
    #expect(!scanning.canScanAgain)

    var updating = scanned
    updating.refresh = AppFeature.Refresh()
    #expect(!updating.canScanAgain)

    var cleaning = scanned
    cleaning.sweep.phase = .cleaning(SweepFeature.Run(batch: []))
    #expect(!cleaning.canScanAgain)
    #expect(cleaning.canSwitchSection)
  }

  @Test func nothingChangesBehindASheet() {
    var review = scanned
    review.section = .sweep
    review.sweep.review = []

    var export = scanned
    export.section = .history
    export.history.export = HistoryFeature.Export(date: Date(timeIntervalSinceReferenceDate: 0))

    var guide = scanned
    guide.isShowingAccessGuide = true

    var access = scanned
    access.folderAccess = FolderAccessFeature.State()

    for state in [review, export, guide, access] {
      #expect(!state.canSwitchSection)
      #expect(!state.canScanAgain)
    }
  }

  /// A review left in another section isn't on screen, so it blocks nothing.
  @Test func onlyTheSheetOfTheSectionOnScreenCounts() {
    var state = scanned
    state.sweep.review = []

    #expect(state.canSwitchSection)
    #expect(state.canScanAgain)
  }

  @Test func eachSectionHasItsOwnShortcut() {
    #expect(AppFeature.Section.allCases.map(\.shortcut.character) == ["1", "2", "3"])
  }
}
