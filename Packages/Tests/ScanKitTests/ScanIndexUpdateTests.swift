import CoreServices
import Foundation
@testable import ScanKit
import Testing

/// Every test works in its own temporary folder.
struct ScanIndexUpdateTests {
  private let folder = FileManager.default.temporaryDirectory
    .appending(path: "vassoura-update-\(UUID().uuidString)", directoryHint: .isDirectory)
  private var home: URL { folder.appending(path: "home", directoryHint: .isDirectory) }
  private var index: ScanIndex { ScanIndex(file: folder.appending(path: "index/index.sqlite")) }
  private let cursor = EventCursor(eventID: 1, volume: "volume")
  private let scanned = Date(timeIntervalSinceReferenceDate: 1_000)
  private var later: Date { scanned.addingTimeInterval(60) }

  private func write(_ path: String, _ bytes: Int) throws {
    let url = home.appending(path: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(repeating: 7, count: bytes).write(to: url)
  }

  private func remove(_ path: String) throws {
    try FileManager.default.removeItem(at: home.appending(path: path))
  }

  private func scan() async throws -> ScanResult {
    try await Scanner(request: ScanRequest(root: home)) { _ in }.run()
  }

  private func save() async throws {
    try await index.save(try await scan(), finishedAt: scanned, cursor: cursor)
  }

  private func update(_ folders: [[String]], subtrees: [[String]] = []) async throws -> IndexUpdate {
    try await index.update(
      FileChanges(folders: Set(folders), subtrees: Set(subtrees), cursor: EventCursor(eventID: 9, volume: "volume")),
      at: later
    )
  }

  /// The stored tree says the same as a new full scan.
  private func expectMatchesAFullScan() async throws {
    let fresh = try await scan()
    let stored = try #require(try await index.load())
    #expect(stored.totalBytes == fresh.totalBytes)
    let found = try await index.find { _ in .descend }
    #expect(found.isEmpty)
    for node in fresh.folders {
      let path = Array(fresh.url(of: node.id).pathComponents.dropFirst(fresh.root.pathComponents.count))
      let children = try await index.children(of: path)
      let expected = node.childIDs.map { fresh.folders[$0] }
      #expect(Set(children.map(\.name)) == Set(expected.map(\.name)), "\(path)")
      for child in children {
        #expect(child.totalBytes == expected.first { $0.name == child.name }?.totalBytes, "\(path) \(child.name)")
      }
    }
  }

  private func cleanUp() {
    try? FileManager.default.removeItem(at: folder)
  }

  /// A scan made with permission measured it, and the permission is gone.
  @Test func aMeasuredLibraryIsNotReadByAnUpdateEither() async throws {
    defer { cleanUp() }
    let library = ["Pictures", "Photos Library.photoslibrary"]
    try write("Pictures/Photos Library.photoslibrary/originals/a", 100_000)
    try await save()
    let measured = try await index.children(of: ["Pictures"]).first?.totalBytes

    try write("Pictures/Photos Library.photoslibrary/originals/b", 500_000)
    _ = try await update([library, library + ["originals"]], subtrees: [["Pictures"]])
    #expect(try await index.children(of: ["Pictures"]).first?.totalBytes == measured)
  }

  @Test func aLibraryTheScanLeftUnreadIsNotReadByAnUpdate() async throws {
    defer { cleanUp() }
    let library = ["Pictures", "Photos Library.photoslibrary"]
    try write("Pictures/Photos Library.photoslibrary/originals/a", 100_000)
    let first = try await Scanner(request: ScanRequest(root: home, skipsMediaLibraries: true)) { _ in }.run()
    try await index.save(first, finishedAt: scanned, cursor: cursor)

    try write("Pictures/Photos Library.photoslibrary/originals/b", 100_000)
    _ = try await update([library + ["originals"]], subtrees: [library])
    #expect(try await index.children(of: library).isEmpty)
    #expect(try await index.load()?.unreadableCount == 1)
  }

  /// Every file and folder below the temporary home.
  private func listing() throws -> [String] {
    try FileManager.default.subpathsOfDirectory(atPath: home.path(percentEncoded: false)).sorted()
  }

  private func refresh(_ cleaned: [[String]], trash: [String]? = [".Trash"]) async throws -> IndexUpdate {
    try await index.refresh(cleaned: cleaned, trash: trash, at: later)
  }

  @Test func aCleanupIsReadFromTheCleanedFoldersAndTheTrash() async throws {
    defer { cleanUp() }
    try write("work/cache/a", 100_000)
    try write("tool/store/kept", 10_000)
    try write("tool/store/gone", 200_000)
    try write(".Trash/old", 10_000)
    try await save()

    // What a cleanup does: one folder moved to the Trash, one emptied in part.
    try FileManager.default.moveItem(
      at: home.appending(path: "work/cache"), to: home.appending(path: ".Trash/cache")
    )
    try remove("tool/store/gone")

    #expect(try await refresh([["work", "cache"], ["tool", "store"]]) == .changed)
    try await expectMatchesAFullScan()
    #expect(try await index.load()?.updatedAt == later)
    #expect(try await index.cursor() == cursor)
  }

  @Test func theFirstItemInTheTrashIsFound() async throws {
    defer { cleanUp() }
    try write("work/cache/a", 100_000)
    try await save()
    try FileManager.default.createDirectory(at: home.appending(path: ".Trash"), withIntermediateDirectories: true)
    try FileManager.default.moveItem(
      at: home.appending(path: "work/cache"), to: home.appending(path: ".Trash/cache")
    )

    #expect(try await refresh([["work", "cache"]]) == .changed)
    try await expectMatchesAFullScan()
  }

  /// As with only some folders granted: there is no history of changes.
  @Test func aScanWithoutACursorIsRefreshedToo() async throws {
    defer { cleanUp() }
    try write("work/cache/a", 100_000)
    try await index.save(try await scan(), finishedAt: scanned)
    try remove("work/cache")

    #expect(try await refresh([["work", "cache"]], trash: nil) == .changed)
    try await expectMatchesAFullScan()
    #expect(try await index.load()?.updatedAt == later)
    #expect(try await index.cursor() == nil)
  }

  @Test func nothingElseIsReadAgain() async throws {
    defer { cleanUp() }
    try write("work/cache/a", 100_000)
    try write("other/b", 100_000)
    try await save()
    let before = try await index.children(of: []).first { $0.name == "other" }?.totalBytes
    try write("other/c", 500_000)

    _ = try await refresh([["work", "cache"], ["never", "stored"]], trash: nil)
    #expect(try await index.children(of: []).first { $0.name == "other" }?.totalBytes == before)
  }

  @Test func refreshingNeverDeletes() async throws {
    defer { cleanUp() }
    try write("work/cache/a", 100_000)
    try write("work/b", 10_000)
    try write(".Trash/old", 10_000)
    try await save()
    let before = try listing()

    _ = try await refresh([["work", "cache"], ["work"], []])
    #expect(try listing() == before)
  }

  @Test func readsAgainOnlyTheFoldersThatChanged() async throws {
    defer { cleanUp() }
    try write("a/b/file", 10_000)
    try write("c/file", 10_000)
    try await save()
    let untouched = try await index.children(of: []).first { $0.name == "c" }?.totalBytes

    try write("a/b/more", 200_000)
    try write("c/unreported", 200_000)
    #expect(try await update([["a", "b"]]) == .changed)

    let top = try await index.children(of: [])
    #expect(top.first?.name == "a")
    #expect(top.first { $0.name == "c" }?.totalBytes == untouched)
    #expect(try await index.load()?.updatedAt == later)
    #expect(try await index.load()?.finishedAt == scanned)
    #expect(try await index.cursor()?.eventID == 9)
  }

  @Test func followsNewRemovedAndReplacedFolders() async throws {
    defer { cleanUp() }
    try write("gone/deep/file", 100_000)
    try write("swapped/old/file", 100_000)
    try write("other/new/file", 50_000)
    try await save()

    try remove("gone")
    try write("fresh/x/y/file", 70_000)
    try remove("swapped")
    try FileManager.default.moveItem(at: home.appending(path: "other"), to: home.appending(path: "swapped"))
    #expect(try await update([[], ["gone", "deep"]]) == .changed)

    try await expectMatchesAFullScan()
  }

  @Test func aChangeInAFolderNotStoredYetIsFoundFromAbove() async throws {
    defer { cleanUp() }
    try write("a/file", 10_000)
    try await save()

    try write("a/new/deeper/file", 90_000)
    #expect(try await update([["a", "new", "deeper"]]) == .changed)

    try await expectMatchesAFullScan()
  }

  @Test func aSubtreeIsReadAgainWhole() async throws {
    defer { cleanUp() }
    try write("a/b/c/file", 10_000)
    try await save()

    try write("a/b/c/more", 90_000)
    #expect(try await update([], subtrees: [["a"]]) == .changed)

    try await expectMatchesAFullScan()
  }

  @Test func countsAFileWithTwoNamesOnce() async throws {
    defer { cleanUp() }
    try write("a/file", 100_000)
    try write("b/other", 10)
    try await save()

    try FileManager.default.linkItem(at: home.appending(path: "a/file"), to: home.appending(path: "b/link"))
    _ = try await update([["a"], ["b"]])
    _ = try await update([["a"], ["b"]])

    #expect(try await index.load()?.totalBytes == scan().totalBytes)
  }

  @Test func theOtherNameCountsTheFileOnceItsFirstNameGoes() async throws {
    defer { cleanUp() }
    try write("a/file", 100_000)
    try write("b/other", 10)
    try FileManager.default.linkItem(at: home.appending(path: "a/file"), to: home.appending(path: "b/link"))
    try await save()

    try remove("a/file")
    _ = try await update([["a"], ["b"]])

    #expect(try await index.load()?.totalBytes == scan().totalBytes)
  }

  @Test func theHistoryOfARealFolderBringsTheIndexUpToDate() async throws {
    defer { cleanUp() }
    try write("a/b/file", 10_000)
    try write("gone/file", 10_000)
    let start = try #require(FileEvents.cursor(for: home))
    try await index.save(try await scan(), finishedAt: scanned, cursor: start)

    try write("a/b/more", 200_000)
    try write("new/deep/file", 90_000)
    try remove("gone")

    // The history is written a moment after the change.
    let expected = try await scan().totalBytes
    for _ in 0..<50 where try await index.load()?.totalBytes != expected {
      try await Task.sleep(for: .milliseconds(100))
      let cursor = try #require(try await index.cursor())
      let changes = try #require(await FileEvents.changes(below: home, since: cursor, ignoring: []))
      #expect(try await index.update(changes, at: later) != .needsFullScan)
    }
    try await expectMatchesAFullScan()
  }

  @Test func nothingNewLeavesTheScanAsItWas() async throws {
    defer { cleanUp() }
    try write("a/file", 10_000)
    try await save()

    #expect(try await update([["a"]]) == .unchanged)
    #expect(try await index.load()?.updatedAt == scanned)
  }

  @Test func asksForAFullScanWhenItCannotUpdate() async throws {
    defer { cleanUp() }
    try write("a/file", 10_000)
    try await index.save(try await scan(), finishedAt: scanned)
    #expect(try await update([["a"]]) == .needsFullScan)

    try await save()
    #expect(try await update([], subtrees: [[]]) == .needsFullScan)
    let old = try await index.update(
      FileChanges(cursor: cursor), at: scanned.addingTimeInterval(ScanIndex.fullScanAfter)
    )
    #expect(old == .needsFullScan)
  }

  @Test func neverDeletesOrChangesTheFilesItReads() async throws {
    defer { cleanUp() }
    try write("a/b/file", 10_000)
    try write("kept/file", 10_000)
    try await save()
    try remove("a")
    try write("new/file", 10_000)
    let before = try FileManager.default.subpathsOfDirectory(atPath: home.path(percentEncoded: false)).sorted()

    _ = try await update([[], ["a", "b"]], subtrees: [["kept"]])

    let after = try FileManager.default.subpathsOfDirectory(atPath: home.path(percentEncoded: false)).sorted()
    #expect(after == before)
  }
}

struct FileEventsTests {
  private func collector() -> FileEvents.Collector {
    FileEvents.Collector(
      root: "/fake/home", ignoring: ["/fake/home/own"],
      changes: FileChanges(cursor: EventCursor(eventID: 1, volume: "volume"))
    )
  }

  @Test func keepsWhatIsBelowTheRootAndNotIgnored() {
    let events = collector()
    events.add("/fake/home/a/b/", 0)
    events.add("/fake/home/own/x/", 0)
    events.add("/fake/elsewhere/", 0)
    events.add("/fake/home/c", FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs))
    events.add("", FSEventStreamEventFlags(kFSEventStreamEventFlagHistoryDone))

    #expect(events.changes.folders == [["a", "b"]])
    #expect(events.changes.subtrees == [["c"]])
    #expect(events.isDone)
    #expect(!events.isLost)
  }

  @Test func aRescanOfAFolderAboveTheRootCoversEverything() {
    let events = collector()
    events.add("/fake", FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs))
    #expect(events.changes.subtrees == [[]])
  }

  @Test(arguments: [
    kFSEventStreamEventFlagUserDropped, kFSEventStreamEventFlagKernelDropped,
    kFSEventStreamEventFlagEventIdsWrapped, kFSEventStreamEventFlagRootChanged,
  ])
  func droppedEventsAreNotTrusted(flag: Int) {
    let events = collector()
    events.add("/fake/home", FSEventStreamEventFlags(flag | kFSEventStreamEventFlagMustScanSubDirs))
    #expect(events.isLost)
  }

  @Test func readsTheHistoryOfARealFolder() async throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: "vassoura-events-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root.appending(path: "a"), withIntermediateDirectories: true)
    let cursor = try #require(FileEvents.cursor(for: root))
    try Data("x".utf8).write(to: root.appending(path: "a/file"))

    // The history is written a moment after the change.
    var folders: Set<[String]> = []
    for _ in 0..<50 where !folders.contains(["a"]) {
      try await Task.sleep(for: .milliseconds(100))
      folders = await FileEvents.changes(below: root, since: cursor, ignoring: [])?.folders ?? []
    }
    #expect(folders.contains(["a"]))
  }

  @Test func anotherHistoryCannotBeRead() async {
    let changes = await FileEvents.changes(
      below: FileManager.default.temporaryDirectory,
      since: EventCursor(eventID: 1, volume: "another"), ignoring: []
    )
    #expect(changes == nil)
  }
}
