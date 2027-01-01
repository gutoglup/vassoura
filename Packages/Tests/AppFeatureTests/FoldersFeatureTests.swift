@testable import AppFeature
import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit
import Testing

@MainActor
@Suite("FoldersFeature")
struct FoldersFeatureTests {
  private let now = Date(timeIntervalSinceReferenceDate: 100_000_000)

  private func folder(_ name: String, bytes: Int64, daysAgo: Double, children: Int = 0) -> IndexedFolder {
    IndexedFolder(
      id: 1,
      name: name,
      totalBytes: bytes,
      lastModified: now.addingTimeInterval(-86_400 * daysAgo),
      lastAccessed: nil,
      childCount: children
    )
  }

  private func store(_ folders: [IndexedFolder]) -> TestStoreOf<FoldersFeature> {
    let scan = IndexedScan(
      root: URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory),
      finishedAt: now,
      totalBytes: 100,
      unreadableCount: 0,
      folders: folders
    )
    let store = TestStore(initialState: FoldersFeature.State(scan: scan)) {
      FoldersFeature()
    } withDependencies: {
      $0.date = .constant(now)
      $0.volume.freeBytes = { _ in 500 }
      $0.scanIndex.children = { _ in [] }
      // Selecting a row asks whether it could go to the Trash.
      $0.cleaner.refusalToTrash = { _, _ in nil }
      $0.nodeProjects.inspect = { _ in nil }
      $0.scanHistory.snapshots = { [] }
      $0.rules.verdict = { url in
        url.lastPathComponent == "Caches"
          ? FolderVerdict(status: .canSweep, owner: "Tests", explanation: "Rebuilt when needed.")
          : .unrecognized
      }
    }
    store.exhaustivity = .off
    return store
  }

  /// The whole app, for what comes from its search of the scan.
  private func app(_ folders: [IndexedFolder]) -> TestStoreOf<AppFeature> {
    var state = AppFeature.State()
    state.lastScan = IndexedScan(
      root: URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory),
      finishedAt: now,
      totalBytes: 100,
      unreadableCount: 0,
      folders: folders
    )
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.date = .constant(now)
      $0.volume.freeBytes = { _ in 500 }
      $0.scanIndex.children = { _ in [] }
      $0.scanHistory.setSweepable = { _, _ in }
      $0.cleaner.appCheck = { { _ in nil } }
      $0.nodeProjects.inspect = { _ in nil }
      $0.scanHistory.snapshots = { [] }
      $0.rules.verdict = { url in
        url.lastPathComponent == "Caches"
          ? FolderVerdict(status: .canSweep, owner: "Tests", explanation: "Rebuilt.", ruleID: "tests.caches")
          : .unrecognized
      }
      $0.cleaner.canRun = { _ in true }
    }
    store.exhaustivity = .off
    return store
  }

  @Test func showsTheTopLevelAndTheFreeSpace() async {
    let store = store([folder("Projects", bytes: 90, daysAgo: 1), folder("Caches", bytes: 10, daysAgo: 60)])

    await store.send(.scanChanged)
    await store.receive(\.freeSpaceLoaded) { $0.freeBytes = 500 }
    #expect(store.state.rows.map(\.name) == ["Projects", "Caches"])
    #expect(store.state.rows.map(\.verdict.status) == [.review, .canSweep])
  }

  @Test func expandingLoadsTheChildrenAndCollapsingHidesThem() async {
    let child = folder("app", bytes: 5, daysAgo: 1)
    let store = store([folder("Projects", bytes: 90, daysAgo: 1, children: 1)])
    store.dependencies.scanIndex.children = { path in path == ["Projects"] ? [child] : [] }

    await store.send(.scanChanged)
    await store.send(.disclosureTapped(["Projects"]))
    await store.receive(\.childrenLoaded)
    #expect(store.state.rows.map(\.path) == [["Projects"], ["Projects", "app"]])
    #expect(store.state.rows.last?.url.path(percentEncoded: false) == "/tmp/fake-home/Projects/app/")

    await store.send(.disclosureTapped(["Projects"]))
    #expect(store.state.rows.map(\.name) == ["Projects"])
  }

  @Test(arguments: [false, true])
  func aFolderThatCannotBeLoadedIsNotShownAsEmptyAndCanBeTriedAgain(filtered: Bool) async {
    let child = folder("Caches", bytes: 5, daysAgo: 60)
    let store = store([folder("Projects", bytes: 90, daysAgo: 1, children: 1)])
    store.dependencies.scanIndex.children = { _ in throw CocoaError(.fileReadUnknown) }

    await store.send(.scanChanged)
    // The filter alone would hide the folder: the failure must still show.
    if filtered { await store.send(.onlyOldToggled(true)) }
    await store.send(.disclosureTapped(["Projects"]))
    await store.receive(\.childrenFailed) { $0.loadFailed = [["Projects"]] }
    #expect(store.state.rows.map(\.path) == [["Projects"]])
    #expect(store.state.rows.first?.loadFailed == true)

    store.dependencies.scanIndex.children = { _ in [child] }
    await store.send(.retryLoadTapped(["Projects"])) { $0.loadFailed = [] }
    await store.receive(\.childrenLoaded)
    #expect(store.state.rows.map(\.path) == [["Projects"], ["Projects", "Caches"]])
    #expect(store.state.rows.first?.loadFailed == false)
  }

  @Test func aSearchByNameDoesNotHideAFolderThatCannotBeLoaded() async {
    let store = store([folder("Projects", bytes: 90, daysAgo: 1, children: 1)])
    store.dependencies.scanIndex.children = { _ in throw CocoaError(.fileReadUnknown) }
    store.dependencies.scanIndex.find = { _ in [] }
    store.dependencies.continuousClock = ImmediateClock()

    await store.send(.scanChanged)
    await store.send(.disclosureTapped(["Projects"]))
    await store.receive(\.childrenFailed) { $0.loadFailed = [["Projects"]] }

    await store.send(.queryChanged("nothing by this name")) { $0.query = "nothing by this name" }
    await store.receive(\.nameSearched)
    #expect(store.state.rows.map(\.path) == [["Projects"]])
    #expect(store.state.rows.first?.loadFailed == true)
  }

  @Test func openedAndClosedRowsTakeTimeToComeAndGo() async {
    let child = folder("app", bytes: 5, daysAgo: 1)
    let store = store([folder("Projects", bytes: 90, daysAgo: 1, children: 1)])
    store.dependencies.scanIndex.children = { _ in [child] }
    let clock = TestClock()
    store.dependencies.continuousClock = clock
    await store.send(.scanChanged)
    await store.send(.animationChanged(true))

    await store.send(.disclosureTapped(["Projects"]))
    await store.receive(\.childrenLoaded)
    #expect(store.state.rows.map(\.motion) == [nil, .entering])
    await clock.advance(by: FoldersFeature.motionDuration)
    await store.receive(\.opened)
    #expect(store.state.rows.map(\.motion) == [nil, nil])

    await store.send(.disclosureTapped(["Projects"]))
    #expect(store.state.rows.map(\.motion) == [nil, .leaving])
    #expect(store.state.rows.first?.isExpanded == false)
    await clock.advance(by: FoldersFeature.motionDuration)
    await store.receive(\.closed)
    #expect(store.state.rows.map(\.name) == ["Projects"])
  }

  @Test(arguments: [false, true])
  func closingAFolderTakesTheSelectionFromInsideIt(isAnimated: Bool) async {
    let child = folder("app", bytes: 5, daysAgo: 1)
    let store = store([folder("Projects", bytes: 90, daysAgo: 1, children: 1)])
    store.dependencies.scanIndex.children = { _ in [child] }
    // Nothing to guess about, so selecting a row only selects it.
    store.dependencies.rules.verdict = { _ in FolderVerdict(status: .protected, owner: "Tests", explanation: "Kept.") }
    store.dependencies.continuousClock = ImmediateClock()
    await store.send(.scanChanged)
    await store.send(.animationChanged(isAnimated))
    await store.send(.disclosureTapped(["Projects"]))
    await store.receive(\.childrenLoaded)
    await store.send(.rowSelected(["Projects", "app"]))

    await store.send(.disclosureTapped(["Projects"]))
    await store.receive(\.rowSelected) { $0.selection = ["Projects"] }
    await store.finish()
    await store.skipReceivedActions()
    #expect(store.state.rows.map(\.name) == ["Projects"])
  }

  @Test func closingAFolderKeepsASelectionOutsideIt() async {
    let child = folder("app", bytes: 5, daysAgo: 1)
    let store = store([
      folder("Projects", bytes: 90, daysAgo: 1, children: 1),
      folder("Caches", bytes: 10, daysAgo: 1),
    ])
    store.dependencies.scanIndex.children = { _ in [child] }
    // Nothing to guess about, so selecting a row only selects it.
    store.dependencies.rules.verdict = { _ in FolderVerdict(status: .protected, owner: "Tests", explanation: "Kept.") }
    await store.send(.scanChanged)
    await store.send(.disclosureTapped(["Projects"]))
    await store.receive(\.childrenLoaded)
    await store.send(.rowSelected(["Caches"]))

    await store.send(.disclosureTapped(["Projects"]))
    await store.finish()
    #expect(store.state.selection == ["Caches"])
  }

  @Test func openingAgainWhileClosingKeepsTheRows() async {
    let child = folder("app", bytes: 5, daysAgo: 1)
    let store = store([folder("Projects", bytes: 90, daysAgo: 1, children: 1)])
    store.dependencies.scanIndex.children = { _ in [child] }
    let clock = TestClock()
    store.dependencies.continuousClock = clock
    await store.send(.scanChanged)
    await store.send(.animationChanged(true))
    await store.send(.disclosureTapped(["Projects"]))
    await store.receive(\.childrenLoaded)

    await store.send(.disclosureTapped(["Projects"]))
    await store.send(.disclosureTapped(["Projects"]))
    await store.receive(\.childrenLoaded)
    await clock.advance(by: FoldersFeature.motionDuration)
    await store.receive(\.opened)
    await store.finish()
    #expect(store.state.rows.map(\.name) == ["Projects", "app"])
    #expect(store.state.rows.map(\.motion) == [nil, nil])
    #expect(store.state.rows.first?.isExpanded == true)
  }

  @Test func filtersCombineAndKeepTheWayToAMatch() async {
    let store = store([
      folder("Projects", bytes: 90, daysAgo: 1, children: 1),
      folder("Caches", bytes: 10, daysAgo: 1),
    ])
    let child = folder("Caches", bytes: 5, daysAgo: 60)
    store.dependencies.scanIndex.children = { _ in [child] }
    await store.send(.scanChanged)

    await store.send(.onlySweepableToggled(true))
    #expect(store.state.rows.map(\.path) == [["Caches"]])

    await store.send(.disclosureTapped(["Projects"]))
    await store.receive(\.childrenLoaded)
    await store.send(.onlyOldToggled(true))
    #expect(store.state.rows.map(\.path) == [["Projects"], ["Projects", "Caches"]])
  }

  @Test(arguments: [(NodeProject.Changes.none, FolderVerdict.Status.canSweep), (.uncommitted, .review)])
  func judgesABuildFolderByItsProject(changes: NodeProject.Changes, status: FolderVerdict.Status) async {
    let store = app([folder("out", bytes: 90, daysAgo: 1)])
    let found = FoundFolder(path: ["out"], totalBytes: 90, lastModified: nil, lastAccessed: nil)
    store.dependencies.scanIndex.find = { visit in visit(["out"]) == .take ? [found] : [] }
    store.dependencies.buildFolders.recognize = { _ in .xcode }
    store.dependencies.buildFolders.inspect = { _ in
      BuildProject(tool: .xcode, name: "app/out", lastActive: .distantPast, changes: changes)
    }

    await store.send(.folders(.scanChanged))
    await store.finish()
    await store.skipReceivedActions()

    #expect(store.state.folders.rows.map(\.verdict.status) == [status])
    #expect(store.state.folders.sweepableBytes == (status == .canSweep ? 90 : 0))
  }

  @Test func theSweepableTotalCoversFoldersNobodyOpened() async {
    let store = app([folder("Projects", bytes: 90, daysAgo: 1, children: 1)])
    store.dependencies.scanIndex.find = { visit in
      #expect(visit(["Projects"]) == .descend)
      #expect(visit(["Projects", "Caches"]) == .take)
      return [FoundFolder(path: ["Projects", "Caches"], totalBytes: 40, lastModified: nil, lastAccessed: nil)]
    }

    await store.send(.folders(.scanChanged))
    await store.receive(\.folders.sweepableFound)
    #expect(store.state.folders.sweepableBytes == 40)
  }

  @Test func onlySweepableOpensTheWayToAMatchAndClosesItAgain() async {
    let child = folder("Caches", bytes: 40, daysAgo: 60)
    let store = app([folder("Projects", bytes: 90, daysAgo: 1, children: 1)])
    store.dependencies.scanIndex.children = { _ in [child] }
    store.dependencies.scanIndex.find = { _ in
      [
        FoundFolder(
          path: ["Projects", "Caches"], totalBytes: 40, lastModified: child.lastModified, lastAccessed: nil
        )
      ]
    }
    await store.send(.folders(.scanChanged))
    await store.receive(\.folders.sweepableFound)

    await store.send(.folders(.onlySweepableToggled(true)))
    await store.receive(\.folders.branchesLoaded)
    #expect(store.state.folders.rows.map(\.path) == [["Projects"], ["Projects", "Caches"]])

    await store.send(.folders(.filtersTurnedOff))
    #expect(store.state.folders.rows.map(\.path) == [["Projects"]])
    #expect(!store.state.folders.isFiltering)
  }

  @Test(arguments: [
    (NodeProject.Changes.none, FolderVerdict.Status.canSweep, Int64(40)),
    (.uncommitted, .review, 0),
  ])
  func projectPackagesAreSweepableOnlyWithNothingUncommitted(
    changes: NodeProject.Changes, status: FolderVerdict.Status, total: Int64
  ) async {
    let packages = folder("node_modules", bytes: 40, daysAgo: 1)
    let store = app([packages])
    let lastActive = now.addingTimeInterval(-86_400 * 120)
    store.dependencies.scanIndex.find = { visit in
      #expect(visit(["app", "node_modules"]) == .take)
      return [FoundFolder(path: ["node_modules"], totalBytes: 40, lastModified: nil, lastAccessed: nil)]
    }
    store.dependencies.nodeProjects.inspect = { _ in
      NodeProject(packageManager: .npm, lastActive: lastActive, changes: changes)
    }

    await store.send(.folders(.scanChanged))
    await store.receive(\.folders.projectsInspected)

    #expect(store.state.folders.sweepableBytes == total)
    #expect(store.state.folders.rows.map(\.verdict.status) == [status])
    #expect(store.state.folders.rows.first?.lastUsed == lastActive)
  }

  @Test func actionsOnlyRevealOrCopy() async {
    let done = LockIsolated<[String]>([])
    let store = store([])
    store.dependencies.fileActions.reveal = { url in done.withValue { $0.append("reveal \(url.lastPathComponent)") } }
    store.dependencies.fileActions.copyPath = { url in done.withValue { $0.append("copy \(url.lastPathComponent)") } }

    await store.send(.revealTapped(URL(filePath: "/tmp/a")))
    await store.finish()
    await store.send(.copyPathTapped(URL(filePath: "/tmp/b")))
    await store.finish()
    #expect(done.value == ["reveal a", "copy b"])
  }

  @Test func copyingACommandOnlyPutsItOnThePasteboard() async {
    let copied = LockIsolated<[String]>([])
    let store = TestStore(initialState: FoldersFeature.State()) {
      FoldersFeature()
    } withDependencies: {
      $0.fileActions.copyText = { text in copied.withValue { $0.append(text) } }
    }
    await store.send(.copyCommandTapped("pnpm store prune"))
    await store.finish()
    #expect(copied.value == ["pnpm store prune"])
  }
}
