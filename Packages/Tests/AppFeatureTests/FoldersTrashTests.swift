@testable import AppFeature
import ClassifierKit
import CleanKit
import ComposableArchitecture
import Foundation
import RulesKit
import ScanKit
import Testing

@MainActor
@Suite("Folders: Move to Trash")
struct FoldersTrashTests {
  private let now = Date(timeIntervalSinceReferenceDate: 100_000_000)
  private let root = URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory)

  private var folderURL: URL { root.appending(path: "stuff", directoryHint: .isDirectory) }

  private var review: FolderReview {
    FolderReview(folder: folderURL, scanRoot: root, offeredAs: .review, sizeInBytes: 90, isUnrecognized: true)
  }

  private var scan: IndexedScan {
    let folder = IndexedFolder(
      id: 1, name: "stuff", totalBytes: 90, lastModified: now, lastAccessed: nil, childCount: 0
    )
    return IndexedScan(root: root, finishedAt: now, totalBytes: 90, unreadableCount: 0, folders: [folder])
  }

  /// Nothing here can move a folder unless a test says it may.
  private func store(
    refusal: CleanRefusal? = nil, reviewed: Result<FolderReview, CleanRefusal>? = nil,
    moved: LockIsolated<[FolderReview]> = LockIsolated([]), failure: CleanRefusal? = nil
  ) async -> TestStoreOf<FoldersFeature> {
    let reviewed = reviewed ?? .success(review)
    let store = TestStore(initialState: FoldersFeature.State(scan: scan)) {
      FoldersFeature()
    } withDependencies: {
      $0.date = .constant(now)
      $0.continuousClock = ImmediateClock()
      // AI stays off: nothing about a folder is asked.
      $0.aiClient.settings = { AISettings() }
      $0.volume.freeBytes = { _ in 500 }
      $0.scanIndex.children = { _ in [] }
      $0.nodeProjects.inspect = { _ in nil }
      $0.rules.verdict = { _ in .unrecognized }
      $0.scanHistory.snapshots = { [] }
      $0.cleaner.refusalToTrash = { _, _ in refusal }
      $0.cleaner.review = { _, _, _ in reviewed }
      $0.cleaner.trash = { review in
        moved.withValue { $0.append(review) }
        return CleanOutcome(item: review.item, trashedBytes: failure == nil ? 90 : 0, refusal: failure)
      }
    }
    store.exhaustivity = .off
    await store.send(.scanChanged)
    await store.skipReceivedActions()
    return store
  }

  @Test func asksBeforeMovingAndForgetsWhatIsGone() async {
    let moved = LockIsolated<[FolderReview]>([])
    let store = await store(moved: moved)

    await store.send(.rowSelected(["stuff"]))
    await store.receive(\.removalChecked) { $0.removal?.status = .available }
    await store.send(.trashTapped) { $0.removal?.status = .reviewing }
    await store.receive(\.trashReviewed)
    #expect(store.state.confirmation?.name == "stuff")
    #expect(store.state.confirmation?.review == review)
    #expect(moved.value.isEmpty, "Nothing moves before the confirmation")

    await store.send(.trashConfirmed) {
      $0.confirmation = nil
      $0.trashing = ["stuff"]
    }
    await store.receive(\.trashFinished)
    await store.receive(\.delegate.trashed)
    #expect(moved.value == [review])
    #expect(store.state.selection == nil)
    #expect(store.state.trashing == nil)
  }

  @Test func cancellingMovesNothing() async {
    let moved = LockIsolated<[FolderReview]>([])
    let store = await store(moved: moved)
    await store.send(.rowSelected(["stuff"]))
    await store.receive(\.removalChecked)
    await store.send(.trashTapped)
    await store.receive(\.trashReviewed)

    await store.send(.trashCancelled) { $0.confirmation = nil }
    await store.send(.trashConfirmed)

    await store.finish()
    #expect(moved.value.isEmpty)
  }

  @Test(arguments: [
    CleanRefusal.protected, .containsProtected, .wholeFolder, .userData, .symbolicLink, .outsideHome, .otherVolume,
    .notGranted, .repository, .inTrash, .appRunning("Xcode"),
  ])
  func neverMovesARefusedFolder(refusal: CleanRefusal) async {
    let moved = LockIsolated<[FolderReview]>([])
    let store = await store(refusal: refusal, moved: moved)

    await store.send(.rowSelected(["stuff"]))
    await store.receive(\.removalChecked) { $0.removal?.status = .refused(refusal) }
    await store.send(.trashTapped)
    await store.send(.trashConfirmed)

    await store.finish()
    #expect(store.state.confirmation == nil)
    #expect(moved.value.isEmpty)
  }

  @Test func aRefusalFoundInsideShowsItsReasonAndAsksNothing() async {
    let moved = LockIsolated<[FolderReview]>([])
    let store = await store(reviewed: .failure(.containsProtected), moved: moved)
    await store.send(.rowSelected(["stuff"]))
    await store.receive(\.removalChecked)

    await store.send(.trashTapped)
    await store.receive(\.trashReviewed) { $0.removal?.status = .refused(.containsProtected) }
    await store.send(.trashConfirmed)

    await store.finish()
    #expect(store.state.confirmation == nil)
    #expect(moved.value.isEmpty)
  }

  @Test func aRefusedMoveSaysWhyAndKeepsTheRow() async {
    let store = await store(failure: .changedSinceReview)
    await store.send(.rowSelected(["stuff"]))
    await store.receive(\.removalChecked)
    await store.send(.trashTapped)
    await store.receive(\.trashReviewed)

    await store.send(.trashConfirmed)
    await store.receive(\.trashFinished) { $0.trashFailure = .changedSinceReview }

    #expect(store.state.rows.map(\.name) == ["stuff"])
    #expect(store.state.selection == ["stuff"])
  }

  @Test func anAnswerForAFolderNoLongerSelectedAsksNothing() async {
    let store = await store()
    let (gate, open) = AsyncStream.makeStream(of: Void.self)
    let answer = review
    store.dependencies.cleaner.review = { _, _, _ in
      for await _ in gate { break }
      return .success(answer)
    }
    await store.send(.rowSelected(["stuff"]))
    await store.receive(\.removalChecked)
    await store.send(.trashTapped)
    await store.send(.rowSelected(nil))
    open.yield()
    await store.finish()
    await store.skipReceivedActions()

    #expect(store.state.confirmation == nil)
    #expect(store.state.removal == nil)
  }

  /// Selecting and asking the AI never lead to the confirmation.
  @Test func nothingIsAskedOrMovedWithoutTheButton() async {
    let moved = LockIsolated<[FolderReview]>([])
    let store = await store(moved: moved)
    store.dependencies.cleaner.review = { _, _, _ in
      Issue.record("Reviewed without the button")
      return .failure(.protected)
    }

    await store.send(.rowSelected(["stuff"]))
    await store.receive(\.removalChecked)
    await store.send(.guess(.askTapped))
    await store.finish()

    #expect(store.state.confirmation == nil)
    #expect(moved.value.isEmpty)
  }

  @Test func bothTabsRefreshRightAfter() async {
    let refreshed = LockIsolated<[[[String]]]>([])
    let trashFlags = LockIsolated<[[String]?]>([])
    var state = AppFeature.State(diskAccess: .granted)
    state.lastScan = scan
    let inside = SweepFeature.Item(
      path: ["stuff", "cache"], url: folderURL, sizeInBytes: 1,
      verdict: FolderVerdict(status: .canSweep, explanation: "")
    )
    let outside = SweepFeature.Item(
      path: ["other"], url: folderURL, sizeInBytes: 1, verdict: FolderVerdict(status: .canSweep, explanation: "")
    )
    state.sweep.items = [inside, outside]
    let store = TestStore(initialState: state) {
      AppFeature()
    } withDependencies: {
      $0.date = .constant(now)
      $0.scanIndex.refresh = { folders, trash, _ in
        refreshed.withValue { $0.append(folders) }
        trashFlags.withValue { $0.append(trash) }
        return .unchanged
      }
      $0.scanIndex.cursor = { nil }
    }
    store.exhaustivity = .off

    await store.send(.folders(.delegate(.trashed(["stuff"]))))
    await store.receive(\.refreshFinished)

    #expect(store.state.sweep.items == [outside])
    #expect(refreshed.value == [[["stuff"]]])
    #expect(trashFlags.value == [[".Trash"]])
  }
}
