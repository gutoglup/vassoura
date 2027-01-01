@testable import AppFeature
import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit
import Testing

@MainActor
@Suite("FoldersFeature search and order")
struct FoldersSearchTests {
  private let now = Date(timeIntervalSinceReferenceDate: 100_000_000)

  /// Projects/app/Caches, Projects/notes and Caches, largest first.
  private var tree: [[String]: [IndexedFolder]] {
    [
      []: [folder("Projects", bytes: 90, daysAgo: 1, children: 2), folder("Caches", bytes: 10, daysAgo: 90)],
      ["Projects"]: [folder("app", bytes: 60, daysAgo: 5, children: 1), folder("notes", bytes: 30, daysAgo: 50)],
      ["Projects", "app"]: [folder("Caches", bytes: 50, daysAgo: 2)],
    ]
  }

  private func folder(_ name: String, bytes: Int64, daysAgo: Double, children: Int = 0) -> IndexedFolder {
    IndexedFolder(
      id: 1, name: name, totalBytes: bytes, lastModified: now.addingTimeInterval(-86_400 * daysAgo),
      lastAccessed: nil, childCount: children
    )
  }

  private func store(
    _ tree: [[String]: [IndexedFolder]]? = nil, verdict: (@Sendable () -> FolderVerdict)? = nil
  ) async -> TestStoreOf<FoldersFeature> {
    let tree = tree ?? self.tree
    let scan = IndexedScan(
      root: URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory),
      finishedAt: now, totalBytes: 100, unreadableCount: 0, folders: tree[[]] ?? []
    )
    let store = TestStore(initialState: FoldersFeature.State(scan: scan)) {
      FoldersFeature()
    } withDependencies: {
      $0.date = .constant(now)
      $0.continuousClock = ImmediateClock()
      $0.volume.freeBytes = { _ in 500 }
      $0.scanIndex.children = { tree[$0] ?? [] }
      // Walks the tree as the index does.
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
      $0.scanHistory.snapshots = { [] }
      $0.rules.verdict = { url in
        if let verdict { return verdict() }
        return url.lastPathComponent == "Caches"
          ? FolderVerdict(status: .canSweep, owner: "Tests", explanation: "Rebuilt when needed.")
          : .unrecognized
      }
    }
    store.exhaustivity = .off
    await store.send(.scanChanged)
    return store
  }

  private func settle(_ store: TestStoreOf<FoldersFeature>) async {
    await store.finish()
    await store.skipReceivedActions(strict: false)
  }

  private func paths(_ store: TestStoreOf<FoldersFeature>) -> [String] {
    store.state.rows.map { $0.path.joined(separator: "/") }
  }

  @Test func findsFoldersInClosedBranchesAndShowsTheirPlace() async {
    let store = await store()

    await store.send(.queryChanged(" cach "))
    await settle(store)
    #expect(paths(store) == ["Projects", "Projects/app", "Projects/app/Caches", "Caches"])
    #expect(!store.state.isSearching)

    await store.send(.queryChanged(""))
    await settle(store)
    #expect(paths(store) == ["Projects", "Caches"])
    #expect(store.state.expanded.isEmpty)
  }

  @Test func aMatchOpenedByHandShowsWhatIsInside() async {
    let store = await store()
    await store.send(.queryChanged("app"))
    await settle(store)
    #expect(paths(store) == ["Projects", "Projects/app"])

    await store.send(.disclosureTapped(["Projects", "app"]))
    await settle(store)
    #expect(paths(store) == ["Projects", "Projects/app", "Projects/app/Caches"])
  }

  @Test func theWayToAMatchStaysWhenClosedByHand() async {
    let store = await store()
    await store.send(.queryChanged("notes"))
    await settle(store)

    await store.send(.disclosureTapped(["Projects"]))
    await settle(store)
    #expect(paths(store) == ["Projects"])

    await store.send(.disclosureTapped(["Projects"]))
    await settle(store)
    #expect(paths(store) == ["Projects", "Projects/notes"])
  }

  @Test func searchWorksWithTheFilters() async {
    let store = await store()
    await store.send(.queryChanged("o"))
    await settle(store)
    #expect(paths(store) == ["Projects", "Projects/notes"])

    await store.send(.onlySweepableToggled(true))
    await settle(store)
    #expect(paths(store).isEmpty)

    await store.send(.queryChanged("caches"))
    await store.send(.onlyOldToggled(true))
    await settle(store)
    #expect(paths(store) == ["Caches"])

    await store.send(.filtersTurnedOff)
    await settle(store)
    #expect(paths(store) == ["Projects", "Projects/app", "Projects/app/Caches", "Caches"])
  }

  @Test func ordersEachLevelAndKeepsFoldersTogether() async {
    let store = await store()
    await store.send(.disclosureTapped(["Projects"]))
    await settle(store)
    #expect(paths(store) == ["Projects", "Projects/app", "Projects/notes", "Caches"])

    await store.send(.orderSelected(.name))
    #expect(paths(store) == ["Caches", "Projects", "Projects/app", "Projects/notes"])

    await store.send(.orderSelected(.lastUsed))
    #expect(paths(store) == ["Caches", "Projects", "Projects/notes", "Projects/app"])
  }

  @Test func listsOnlySoManyMatchesAndSaysSo() async {
    let count = FoldersFeature.matchLimit + 5
    let folders = (0..<count).map { folder("item \($0)", bytes: Int64(count - $0), daysAgo: 1) }
    let store = await store([[]: [folder("box", bytes: 900, daysAgo: 1, children: count)], ["box"]: folders])

    await store.send(.queryChanged("item"))
    await settle(store)
    #expect(store.state.hiddenMatches == 5)
  }

  /// Every folder read used to rebuild the list, and judge all of it again.
  @Test func opensTheWayToManyMatchesWithoutStartingOver() async {
    let boxes = 100
    let siblings = 20
    var tree: [[String]: [IndexedFolder]] = [
      []: (0..<boxes).map { folder("box \($0)", bytes: Int64(1000 - $0), daysAgo: 1, children: siblings + 1) },
    ]
    for box in 0..<boxes {
      tree[["box \(box)"]] = [folder("wanted", bytes: 50, daysAgo: 1)]
        + (0..<siblings).map { folder("other \($0)", bytes: 1, daysAgo: 1) }
    }
    let judged = LockIsolated(0)
    let store = await store(tree) {
      judged.withValue { $0 += 1 }
      return .unrecognized
    }
    await settle(store)
    judged.setValue(0)

    await store.send(.queryChanged("wanted"))
    await settle(store)

    #expect(paths(store).count == boxes * 2)
    #expect(judged.value <= boxes * 10)
  }

  @Test func aFolderThatCannotBeReadDoesNotHideTheOtherMatches() async {
    let store = await store()
    let tree = tree
    store.dependencies.scanIndex.children = { path in
      if path == ["Projects", "app"] { throw CocoaError(.fileReadCorruptFile) }
      return tree[path] ?? []
    }

    await store.send(.queryChanged("caches"))
    await settle(store)

    #expect(paths(store) == ["Projects", "Projects/app", "Caches"])
    #expect(store.state.loadFailed == [["Projects", "app"]])
    #expect(!store.state.isSearching)
  }

  @Test func clearingTheSearchDropsALateResult() async {
    let store = await store()
    await store.send(.queryChanged("app"))
    await store.send(.queryChanged(""))
    await settle(store)
    #expect(store.state.nameSearch == nil)
    #expect(paths(store) == ["Projects", "Caches"])
  }
}
