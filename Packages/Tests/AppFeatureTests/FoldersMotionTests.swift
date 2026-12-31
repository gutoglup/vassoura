@testable import AppFeature
import ComposableArchitecture
import DesignSystem
import Foundation
import RulesKit
import ScanKit
import Testing

/// Large folders open and close at once: animating every row froze the app.
@MainActor
@Suite("Folders motion")
struct FoldersMotionTests {
  private typealias Path = FoldersFeature.Path

  private func folders(_ count: Int, prefix: String = "child") -> [IndexedFolder] {
    (0..<count).map { index in
      IndexedFolder(
        id: 1, name: "\(prefix)-\(index)", totalBytes: Int64(1_000 - index), lastModified: nil, lastAccessed: nil,
        childCount: 1
      )
    }
  }

  /// A scan with one folder, `Projects`, with the animation on.
  private func store(_ children: [Path: [IndexedFolder]]) async -> TestStoreOf<FoldersFeature> {
    let scan = IndexedScan(
      root: URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory),
      finishedAt: Date(timeIntervalSinceReferenceDate: 0),
      totalBytes: 100,
      unreadableCount: 0,
      folders: [
        IndexedFolder(
          id: 1, name: "Projects", totalBytes: 90, lastModified: nil, lastAccessed: nil, childCount: 1
        )
      ]
    )
    let store = TestStore(initialState: FoldersFeature.State(scan: scan)) {
      FoldersFeature()
    } withDependencies: {
      $0.date = .constant(Date(timeIntervalSinceReferenceDate: 0))
      $0.volume.freeBytes = { _ in 500 }
      $0.scanIndex.children = { children[$0] ?? [] }
      $0.rules.verdict = { _ in .unrecognized }
      $0.scanHistory.snapshots = { [] }
      $0.continuousClock = TestClock()
    }
    store.exhaustivity = .off
    await store.send(.animationChanged(true))
    return store
  }

  @Test(arguments: [
    (FoldersFeature.motionLimit, RowMotion.entering, RowMotion.leaving),
    (FoldersFeature.motionLimit + 1, nil, nil),
  ])
  func onlySmallFoldersMove(count: Int, entering: RowMotion?, leaving: RowMotion?) async {
    let store = await store([["Projects"]: folders(count)])

    await store.send(.disclosureTapped(["Projects"]))
    await store.receive(\.childrenLoaded)
    #expect(store.state.rows.count == count + 1)
    #expect(store.state.rows.dropFirst().allSatisfy { $0.motion == entering })

    await store.send(.disclosureTapped(["Projects"]))
    // Rows that shrink stay for a while. The others are gone at once.
    #expect(store.state.rows.count == (leaving == nil ? 1 : count + 1))
    #expect(store.state.rows.dropFirst().allSatisfy { $0.motion == leaving })
    await store.skipInFlightEffects(strict: false)
  }

  @Test func aLargeFolderReadBeforeOpensAtOnce() async {
    let store = await store([["Projects"]: folders(FoldersFeature.motionLimit + 1)])
    await store.send(.disclosureTapped(["Projects"]))
    await store.receive(\.childrenLoaded)
    await store.send(.disclosureTapped(["Projects"]))

    await store.send(.disclosureTapped(["Projects"]))
    #expect(store.state.rows.count == FoldersFeature.motionLimit + 2)
    #expect(store.state.rows.allSatisfy { $0.motion == nil })
    await store.skipInFlightEffects(strict: false)
  }

  @Test func foldersOpenInsideCountToo() async {
    let half = FoldersFeature.motionLimit / 2
    let store = await store([
      ["Projects"]: folders(half),
      ["Projects", "child-0"]: folders(half + 1, prefix: "inner"),
    ])
    await store.send(.disclosureTapped(["Projects"]))
    await store.receive(\.childrenLoaded)
    await store.send(.disclosureTapped(["Projects", "child-0"]))
    await store.receive(\.childrenLoaded)

    await store.send(.disclosureTapped(["Projects"]))
    #expect(store.state.rows.map(\.name) == ["Projects"])
    await store.skipInFlightEffects(strict: false)
  }
}
