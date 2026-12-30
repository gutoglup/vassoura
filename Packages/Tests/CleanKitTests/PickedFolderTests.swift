@testable import CleanKit
import Foundation
@testable import RulesKit
import Testing

/// Folders picked by hand in the folder list. Everything happens in a throwaway
/// home, and permanent deletion fails the test.
struct PickedFolderTests {
  private func picker(_ sandbox: Sandbox, running: String? = nil) -> Cleaner {
    var cleaner = sandbox.cleaner(running: running)
    cleaner.delete = { Issue.record("Deleted for good: \($0)") }
    return cleaner
  }

  private func refusal(
    _ cleaner: Cleaner, _ folder: URL, root: URL, offeredAs: FolderVerdict.Status = .review
  ) async -> CleanRefusal? {
    do {
      _ = try await cleaner.review(folder, scanRoot: root, offeredAs: offeredAs)
      return nil
    } catch {
      return error as? CleanRefusal
    }
  }

  /// Refused before the confirmation, and also if a confirmation existed anyway.
  private func expectLeftAlone(
    _ cleaner: Cleaner, _ folder: URL, root: URL, as expected: [CleanRefusal],
    sourceLocation: SourceLocation = #_sourceLocation
  ) async {
    let asked = await refusal(cleaner, folder, root: root)
    let forced = await cleaner.trash(
      FolderReview(folder: folder, scanRoot: root, offeredAs: .review, sizeInBytes: 1, isUnrecognized: true)
    )
    #expect(asked.map(expected.contains) == true, "\(String(describing: asked))", sourceLocation: sourceLocation)
    #expect(
      forced.refusal.map(expected.contains) == true, "\(String(describing: forced.refusal))",
      sourceLocation: sourceLocation
    )
  }

  private func count(_ folder: URL) throws -> Int {
    try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).count
  }

  @Test func movesAnUnknownFolderToTheTrashAndRecordsIt() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("stuff/a/b")
    let cleaner = picker(sandbox)

    let review = try await cleaner.review(sandbox.folder("stuff"), scanRoot: sandbox.home, offeredAs: .review)
    #expect(review.isUnrecognized)
    #expect(review.sizeInBytes >= 4096)
    #expect(sandbox.exists("stuff/a/b"), "Asking moves nothing")

    let outcome = await cleaner.trash(review)

    #expect(outcome.refusal == nil)
    #expect(outcome.item.method == .trash)
    #expect(outcome.trashedBytes >= 4096)
    #expect(outcome.freedBytes == 0)
    #expect(!sandbox.exists("stuff"))
    #expect(try count(sandbox.trash) == 1)
    #expect(try sandbox.history.records().map(\.result) == [.movedToTrash])
  }

  @Test(arguments: [
    "Documents", "Documents/work", "documents/Work", "DOCUMENTS", "Desktop", "Pictures/x", "Movies", "Music", ".ssh",
    ".gnupg", ".vassoura", "Library", "library", "Library/Application Support", "Library/Containers",
    "Library/Developer", "Library/Developer/CoreSimulator", "Library/Developer/CoreSimulator/Devices/abc",
    "Library/Mail/v10", "LIBRARY/mail", "Library/Keychains", "Library/Mobile Documents/x", "Library/CloudStorage/d",
    "Library/Application Support/Vassoura", "Library/Containers/io.github.gutoglup.Vassoura/Data",
    "Library/Containers/com.docker.docker", "library/containers/COM.DOCKER.DOCKER", ".android", ".android/avd",
    "stuff/Old.photoslibrary", "stuff/Old.photoslibrary/originals",
  ])
  func neverMovesProtectedFoldersOrUserData(path: String) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(path)/keep")

    await expectLeftAlone(
      picker(sandbox), sandbox.folder(path), root: sandbox.home, as: [.protected, .userData, .containsProtected]
    )
    #expect(sandbox.exists("\(path)/keep"))
    #expect(try count(sandbox.trash) == 0)
  }

  @Test(arguments: ["Library", "Library/Developer/CoreSimulator", "Library/Containers", ".android"])
  func neverMovesAFolderThatHoldsAProtectedOne(path: String) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(path)/keep")

    await expectLeftAlone(picker(sandbox), sandbox.folder(path), root: sandbox.home, as: [.containsProtected])
    #expect(sandbox.exists("\(path)/keep"))
  }

  /// What only looking inside can tell.
  @Test(arguments: ["stuff/deep/er/forbidden", "stuff/deep/Old.photoslibrary", "stuff/own-data"])
  func neverMovesAFolderWithSomethingToKeepDeepInside(path: String) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(path)/keep")
    var cleaner = picker(sandbox)
    cleaner.verdict = { url in
      switch url.lastPathComponent {
      case "forbidden": FolderVerdict(status: .protected, explanation: "")
      case "own-data": FolderVerdict(status: .review, explanation: "", ruleID: "x.data", isUserData: true)
      default: .unrecognized
      }
    }

    #expect(await refusal(cleaner, sandbox.folder("stuff"), root: sandbox.home) == .containsProtected)
    #expect(sandbox.exists("\(path)/keep"))
  }

  @Test func neverMovesTheHomeFolderTheScanRootOrWhatHoldsThem() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Projects/scanned/inner/a")
    try sandbox.file("Elsewhere/b")
    let cleaner = picker(sandbox)
    let scanned = sandbox.folder("Projects/scanned")

    for folder in [sandbox.home, sandbox.root] {
      await expectLeftAlone(cleaner, folder, root: sandbox.home, as: [.wholeFolder])
    }
    let others = ["Projects/SCANNED", "Projects", "Elsewhere"].map(sandbox.folder)
    for folder in [scanned] + others {
      await expectLeftAlone(cleaner, folder, root: scanned, as: [.wholeFolder])
    }
    await expectLeftAlone(cleaner, sandbox.trash, root: sandbox.home, as: [.outsideHome])
    #expect(sandbox.exists("Projects/scanned/inner/a"))
    #expect(sandbox.exists("Elsewhere/b"))
  }

  @Test func neverMovesThroughALinkOrDotDot() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Documents/taxes/keep")
    try sandbox.file("stuff/real/keep")
    try sandbox.file("Projects/x")
    let toDocuments = sandbox.home.appending(path: "Projects/documents")
    try FileManager.default.createSymbolicLink(at: toDocuments, withDestinationURL: sandbox.folder("Documents"))
    let toReal = sandbox.home.appending(path: "Projects/real")
    try FileManager.default.createSymbolicLink(at: toReal, withDestinationURL: sandbox.folder("stuff/real"))
    let cleaner = picker(sandbox)

    let refused: [(URL, [CleanRefusal])] = [
      (toDocuments, [.symbolicLink]),
      (toDocuments.appending(path: "taxes"), [.protected]),
      (toReal, [.symbolicLink]),
      (sandbox.folder("Projects/../stuff/real"), [.symbolicLink]),
      (sandbox.folder("stuff/../Documents/taxes"), [.protected, .userData]),
      (sandbox.folder("Projects/.."), [.wholeFolder]),
    ]
    for (folder, expected) in refused {
      await expectLeftAlone(cleaner, folder, root: sandbox.home, as: expected)
    }
    #expect(sandbox.exists("Documents/taxes/keep"))
    #expect(sandbox.exists("stuff/real/keep"))
    #expect(try count(sandbox.trash) == 0)
  }

  @Test func aLinkInsideGoesAsALinkAndItsTargetStays() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Documents/taxes/keep")
    try sandbox.file("stuff/a")
    try FileManager.default.createSymbolicLink(
      at: sandbox.home.appending(path: "stuff/shortcut"), withDestinationURL: sandbox.folder("Documents")
    )
    let cleaner = picker(sandbox)

    let review = try await cleaner.review(sandbox.folder("stuff"), scanRoot: sandbox.home, offeredAs: .review)
    let outcome = await cleaner.trash(review)

    #expect(outcome.refusal == nil)
    #expect(sandbox.exists("Documents/taxes/keep"))
  }

  @Test(arguments: ["stuff", "stuff/inner"])
  func neverMovesAnotherDisk(mounted: String) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("stuff/inner/keep")
    var cleaner = picker(sandbox)
    let name = URL(filePath: mounted).lastPathComponent
    cleaner.device = { $0.lastPathComponent == name ? 2 : 1 }

    #expect(await refusal(cleaner, sandbox.folder("stuff"), root: sandbox.home) == .otherVolume)
    #expect(sandbox.exists("stuff/inner/keep"))
  }

  @Test func neverMovesFromAScannedFolderOnAnotherDisk() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("disk/inner/keep")
    var cleaner = picker(sandbox)
    cleaner.device = { $0.pathComponents.contains("disk") ? 2 : 1 }

    await expectLeftAlone(
      cleaner, sandbox.folder("disk/inner"), root: sandbox.folder("disk"), as: [.otherVolume]
    )
    #expect(sandbox.exists("disk/inner/keep"))
  }

  @Test func inTheSandboxOnlyWhatIsInsideAGrantedFolderMoves() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("granted/inner/a")
    try sandbox.file("granted-not/b")
    var cleaner = picker(sandbox)
    let granted = sandbox.folder("granted")
    cleaner.granted = { [granted] }

    for folder in [granted, sandbox.folder("granted-not")] {
      await expectLeftAlone(cleaner, folder, root: sandbox.home, as: [.notGranted])
    }
    #expect(sandbox.exists("granted/inner/a"))
    #expect(sandbox.exists("granted-not/b"))

    let review = try await cleaner.review(sandbox.folder("granted/inner"), scanRoot: sandbox.home, offeredAs: .review)
    #expect(await cleaner.trash(review).refusal == nil)

    cleaner.granted = { [] }
    await expectLeftAlone(cleaner, granted, root: sandbox.home, as: [.notGranted])
  }

  @Test func neverMovesWhileTheOwnerIsOpen() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Library/Developer/Xcode/DerivedData/a")
    var cleaner = picker(sandbox)

    cleaner.apps = RunningApps { _ in "Xcode" }
    await expectLeftAlone(
      cleaner, sandbox.folder("Library/Developer/Xcode/DerivedData"), root: sandbox.home, as: [.appRunning("Xcode")]
    )
    // Also when the folder only holds what the app is using.
    cleaner.apps = RunningApps { $0.hasPrefix("xcode.") ? "Xcode" : nil }
    #expect(
      await refusal(cleaner, sandbox.folder("Library/Developer/Xcode"), root: sandbox.home) == .appRunning("Xcode")
    )
    #expect(sandbox.exists("Library/Developer/Xcode/DerivedData/a"))
  }

  @Test func neverMovesAnAppOpenedAfterTheConfirmation() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("stuff/a")
    var cleaner = picker(sandbox)
    let review = try await cleaner.review(sandbox.folder("stuff"), scanRoot: sandbox.home, offeredAs: .review)

    cleaner.apps = RunningApps { _ in "A GitHub Actions job" }

    #expect(await cleaner.trash(review).refusal == .appRunning("A GitHub Actions job"))
    #expect(sandbox.exists("stuff/a"))
    #expect(try sandbox.history.records().map(\.result) == [.notCleaned])
  }

  enum Change: CaseIterable {
    case added, addedDeep, rewritten, removed, replaced, swappedForLink, repository, protectedInside
  }

  @Test(arguments: Change.allCases)
  func neverMovesAFolderThatChangedAfterTheConfirmation(change: Change) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("stuff/inner/a")
    try sandbox.file("stuff/b")
    try sandbox.file("Documents/keep")
    let cleaner = picker(sandbox)
    let folder = sandbox.folder("stuff")
    let review = try await cleaner.review(folder, scanRoot: sandbox.home, offeredAs: .review)
    let manager = FileManager.default

    switch change {
    case .added: try sandbox.file("stuff/new")
    case .addedDeep: try sandbox.file("stuff/inner/new")
    case .rewritten: try Data([1]).write(to: sandbox.home.appending(path: "stuff/b"))
    case .removed: try manager.removeItem(at: sandbox.home.appending(path: "stuff/b"))
    case .replaced:
      try manager.moveItem(at: folder, to: sandbox.folder("old"))
      try manager.copyItem(at: sandbox.folder("old"), to: folder)
    case .swappedForLink:
      try manager.moveItem(at: folder, to: sandbox.folder("old"))
      try manager.createSymbolicLink(
        at: sandbox.home.appending(path: "stuff"), withDestinationURL: sandbox.folder("Documents")
      )
    case .repository: try sandbox.file("stuff/inner/.git/HEAD")
    case .protectedInside: try sandbox.file("stuff/inner/Mine.photoslibrary/a")
    }
    let outcome = await cleaner.trash(review)

    #expect(outcome.refusal != nil)
    #expect(try count(sandbox.trash) == 0)
    #expect(sandbox.exists("Documents/keep"))
    #expect(try sandbox.history.records().map(\.result) == [.notCleaned])
  }
}

/// The other ways a move can be refused.
extension PickedFolderTests {
  @Test func aFailedMoveToTheTrashLeavesTheFolderAndDeletesNothing() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("stuff/a")
    var cleaner = picker(sandbox)
    cleaner.moveToTrash = { _ in throw CocoaError(.featureUnsupported) }
    let review = try await cleaner.review(sandbox.folder("stuff"), scanRoot: sandbox.home, offeredAs: .review)

    let outcome = await cleaner.trash(review)

    guard case .failed = outcome.refusal else {
      Issue.record("\(String(describing: outcome.refusal))")
      return
    }
    #expect(outcome.trashedBytes == 0)
    #expect(sandbox.exists("stuff/a"))
  }

  @Test func neverMovesWhatOnlyItsOwnCommandMayClean() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file(".android/avd/phone/a")

    await expectLeftAlone(picker(sandbox), sandbox.folder(".android/avd/phone"), root: sandbox.home, as: [.userData])
    #expect(sandbox.exists(".android/avd/phone/a"))
  }

  @Test func neverMovesWhatCannotBeReadOrIsAlreadyInTheTrash() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("stuff/closed/a")
    try sandbox.file(".Trash/old/a")
    let closed = sandbox.folder("stuff/closed").path(percentEncoded: false)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: closed)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: closed) }
    let cleaner = picker(sandbox)

    #expect(await refusal(cleaner, sandbox.folder("stuff"), root: sandbox.home) == .unreadable)
    await expectLeftAlone(cleaner, sandbox.folder(".Trash/old"), root: sandbox.home, as: [.inTrash])
    #expect(sandbox.exists(".Trash/old/a"))
    #expect(sandbox.exists("stuff"))
  }

  @Test func neverMovesAsRootOrWithoutHistory() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("stuff/a")
    var cleaner = picker(sandbox)
    let review = try await cleaner.review(sandbox.folder("stuff"), scanRoot: sandbox.home, offeredAs: .review)

    cleaner.isRoot = { true }
    #expect(await cleaner.trash(review).refusal == .runningAsRoot)

    cleaner.isRoot = { false }
    try FileManager.default.removeItem(at: sandbox.history.file)
    try FileManager.default.createDirectory(at: sandbox.history.file, withIntermediateDirectories: true)
    #expect(await cleaner.trash(review).refusal == .historyUnavailable)
    #expect(sandbox.exists("stuff/a"))
  }
}

/// Folders that have to do with a git repository.
extension PickedFolderTests {
  @Test(arguments: ["Projects", "Projects/app", "Projects/app/src"])
  func movesAFolderOfARepositoryOnlyAfterSayingSo(path: String) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Projects/app/.git/HEAD")
    try sandbox.file("Projects/app/src/new.swift")
    let cleaner = picker(sandbox)

    let review = try await cleaner.review(sandbox.folder(path), scanRoot: sandbox.home, offeredAs: .review)
    #expect(review.isInRepository)
    var untold = review
    untold.isInRepository = false
    #expect(await cleaner.trash(untold).refusal == .changedSinceReview)
    #expect(sandbox.exists("Projects/app/src/new.swift"))

    #expect(await cleaner.trash(review).refusal == nil)
    #expect(!sandbox.exists(path))
    #expect(try count(sandbox.trash) == 1)
  }

  /// In a linked worktree, `.git` is a file.
  @Test func movesAFolderOfWorktreesOnlyAfterSayingSo() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("worktrees/feature/.git")
    let cleaner = picker(sandbox)

    let review = try await cleaner.review(sandbox.folder("worktrees"), scanRoot: sandbox.home, offeredAs: .review)

    #expect(review.isInRepository)
    #expect(await cleaner.trash(review).refusal == nil)
    #expect(!sandbox.exists("worktrees"))
  }

  @Test(arguments: ["Projects/app/.git", "Projects/app/.git/objects", "Projects/app/.GIT"])
  func neverMovesTheGitFolderOfARepository(path: String) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Projects/app/.git/objects/a")

    #expect(picker(sandbox).refusalToTrash(sandbox.folder(path), scanRoot: sandbox.home) == .repository)
    await expectLeftAlone(picker(sandbox), sandbox.folder(path), root: sandbox.home, as: [.repository])
    #expect(sandbox.exists("Projects/app/.git/objects/a"))
  }

  @Test func neverMovesAFolderThatJoinedARepositoryAfterTheConfirmation() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Projects/app/src/a")
    let cleaner = picker(sandbox)
    let review = try await cleaner.review(
      sandbox.folder("Projects/app/src"), scanRoot: sandbox.home, offeredAs: .review
    )
    #expect(!review.isInRepository)

    try sandbox.file("Projects/app/.git/HEAD")

    #expect(await cleaner.trash(review).refusal == .changedSinceReview)
    #expect(sandbox.exists("Projects/app/src/a"))
  }
}
