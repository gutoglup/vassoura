// Copied by scripts/pr-report.sh into a temporary checkout of a pull request. Made-up folders only.
// Also the model for the scenes of another view: keep the suite name, change the state and the view.
@testable import AppFeature
import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit
import SwiftUI
import Testing

@MainActor
@Suite struct PRSnapshotTests {
  private let now = Date()

  private var tree: [[String]: [IndexedFolder]] {
    [
      []: [folder("Projects", 42, 1, 3), folder("Library", 31, 2, 1), folder("Movies", 18, 200)],
      ["Projects"]: [folder("web-shop", 24, 3, 1), folder("ios-demo", 13, 120, 1), folder("notes", 5, 50)],
      ["Projects", "web-shop"]: [folder("Caches", 11, 3)],
      ["Projects", "ios-demo"]: [folder("Caches", 6, 120)],
      ["Library"]: [folder("Caches", 22, 2)],
    ]
  }

  private func folder(_ name: String, _ gigabytes: Double, _ days: Double, _ children: Int = 0) -> IndexedFolder {
    IndexedFolder(
      id: 1, name: name, totalBytes: Int64(gigabytes * 1e9), lastModified: now.addingTimeInterval(-86_400 * days),
      lastAccessed: nil, childCount: children
    )
  }

  @Test func render() async throws {
    let scenes = [("size", "1-ordered-by-size"), ("name", "2-ordered-by-name"), ("search", "3-search-for-cach")]
    for (scene, name) in scenes {
      let state = await state(for: scene)
      // An empty reducer: the view can send what it likes, nothing runs.
      let store = Store(initialState: state) { EmptyReducer<AppFeature.State, AppFeature.Action>() }
      try await PRSnapshot.draw(name) { FoldersView(store: store) }
    }
  }

  private func state(for scene: String) async -> AppFeature.State {
    let tree = tree
    let scan = IndexedScan(
      root: URL(filePath: "/tmp/sample-home", directoryHint: .isDirectory), finishedAt: now,
      totalBytes: 91_000_000_000, unreadableCount: 0, folders: tree[[]] ?? []
    )
    let store = TestStore(initialState: FoldersFeature.State(scan: scan)) {
      FoldersFeature()
    } withDependencies: {
      $0.date = .constant(now)
      $0.continuousClock = ImmediateClock()
      $0.volume.freeBytes = { _ in 120_000_000_000 }
      $0.scanIndex.children = { tree[$0] ?? [] }
      $0.scanIndex.find = { visit in
        var found: [FoundFolder] = []
        var pending: [[String]] = [[]]
        while let parent = pending.popLast() {
          for child in tree[parent] ?? [] {
            let path = parent + [child.name]
            let choice = visit(path)
            if choice == .take || choice == .takeAndDescend {
              found.append(
                FoundFolder(
                  path: path, totalBytes: child.totalBytes, lastModified: child.lastModified, lastAccessed: nil
                )
              )
            }
            if choice == .descend || choice == .takeAndDescend { pending.append(path) }
          }
        }
        return found
      }
      $0.cleaner.refusalToTrash = { _, _ in nil }
      $0.nodeProjects.inspect = { _ in nil }
      $0.rules.verdict = { url in
        url.lastPathComponent == "Caches"
          ? FolderVerdict(status: .canSweep, owner: "Sample", explanation: "Rebuilt when needed.")
          : .unrecognized
      }
    }
    store.exhaustivity = .off
    await store.send(.scanChanged)
    await settle(store)
    if scene == "search" {
      await store.send(.queryChanged("cach"))
    } else {
      await store.send(.disclosureTapped(["Projects"]))
      if scene == "name" { await store.send(.orderSelected(.name)) }
    }
    await settle(store)
    var state = AppFeature.State()
    state.folders = store.state
    return state
  }

  private func settle(_ store: TestStoreOf<FoldersFeature>) async {
    await store.finish()
    await store.skipReceivedActions(strict: false)
  }
}
