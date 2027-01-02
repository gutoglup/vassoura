@testable import CleanKit
import Foundation
@testable import RulesKit
import Testing

/// A throwaway home folder, with a folder standing in for the Trash.
struct Sandbox {
  let root = FileManager.default.temporaryDirectory
    .appending(path: "vassoura-clean-\(UUID().uuidString)", directoryHint: .isDirectory)
  var home: URL { root.appending(path: "home", directoryHint: .isDirectory) }
  var trash: URL { root.appending(path: "trash", directoryHint: .isDirectory) }
  let ran = Recorder()

  init() throws {
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
  }

  @discardableResult
  func file(_ path: String) throws -> URL {
    let url = home.appending(path: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(repeating: 1, count: 4096).write(to: url)
    return url
  }

  func folder(_ path: String) -> URL { home.appending(path: path, directoryHint: .isDirectory) }

  func exists(_ path: String) -> Bool {
    FileManager.default.fileExists(atPath: home.appending(path: path).path(percentEncoded: false))
  }

  var history: CleanHistory { CleanHistory(file: root.appending(path: "history.jsonl")) }

  func cleaner(
    running: String? = nil, project: NodeProject? = nil,
    commands: CommandRunner? = nil, delete: (@Sendable (URL) throws -> Void)? = nil
  ) -> Cleaner {
    let engine = RuleEngine.builtIn(home: home)
    let trash = trash
    let ran = ran
    return Cleaner(
      protection: Protection(home: home, userDataFolders: UserData.folders(home: home)),
      history: history,
      apps: RunningApps { _ in running },
      commands: commands ?? CommandRunner { command, _ in ran.append(command.name) },
      verdict: { engine.verdict(for: $0) },
      project: { _ in project },
      moveToTrash: {
        let target = trash.appending(path: UUID().uuidString)
        try FileManager.default.moveItem(at: $0, to: target)
        return target
      },
      delete: delete ?? { try FileManager.default.removeItem(at: $0) },
      now: { Date(timeIntervalSinceReferenceDate: 100_000_000) },
      isRoot: { false }
    )
  }

  /// A committed package with its `.build`, in the temporary home.
  func package(_ path: String, git: Git) throws {
    try file("\(path)/Package.swift")
    try file("\(path)/.build/arm64-apple-macosx/App.o")
    try file("\(path)/.build/checkouts/dependency/.git/HEAD")
    try Data(#"{"object":{},"version":7}"#.utf8)
      .write(to: home.appending(path: "\(path)/.build/workspace-state.json"))
    try Data(".build/\n".utf8).write(to: home.appending(path: "\(path)/.gitignore"))
    for arguments in [["init", "-q"], ["add", "-A"], ["commit", "-qm", "start"]] {
      _ = try git.output(
        arguments, in: folder(path),
        overrides: ["user.name=Test", "user.email=test@example.com", "commit.gpgsign=false"]
      )
    }
  }

  /// The real recognition and project inspection of build folders.
  func builds(git: Git) -> BuildFolderClient {
    let inspector = BuildFolderInspector(git: git)
    return BuildFolderClient(recognize: { inspector.recognize($0) }, inspect: { inspector.inspect($0) })
  }

  func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

final class Recorder: @unchecked Sendable {
  private let lock = NSLock()
  private var values: [String] = []
  var all: [String] { lock.withLock { values } }
  func append(_ value: String) { lock.withLock { values.append(value) } }
}

private let derivedData = "Library/Developer/Xcode/DerivedData"

struct CleanerTests {
  @Test func movesACacheToTheTrashAndRecordsIt() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(derivedData)/app/build.o")

    let outcome = await sandbox.cleaner()
      .clean(CleanItem(folder: sandbox.folder(derivedData), offeredAs: .canSweep))

    #expect(outcome.refusal == nil)
    #expect(outcome.trashedBytes >= 4096)
    #expect(outcome.freedBytes == 0)
    #expect(!sandbox.exists(derivedData))
    #expect(try sandbox.history.records().map(\.result) == [.movedToTrash])
  }

  /// The scheduled cleanup uses the same Cleaner, so its records must put back too.
  @Test func anItemMovedToTheTrashGoesBackFromTheHistory() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(derivedData)/app/build.o")

    _ = await sandbox.cleaner()
      .clean(CleanItem(folder: sandbox.folder(derivedData), offeredAs: .canSweep))

    let record = try #require(try sandbox.history.records().first)
    #expect(record.result == .movedToTrash)
    #expect(record.trashed != nil)
    _ = try PutBack(boundary: sandbox.home.path(percentEncoded: false)).perform(record).get()
    #expect(sandbox.exists(derivedData))
  }

  @Test func deletesForGoodOnlyWhenAsked() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(derivedData)/a")

    let outcome = await sandbox.cleaner().clean(
      CleanItem(folder: sandbox.folder(derivedData), method: .deletePermanently, offeredAs: .canSweep)
    )

    #expect(outcome.freedBytes >= 4096)
    #expect(try FileManager.default.contentsOfDirectory(atPath: sandbox.trash.path).isEmpty)
    #expect(try sandbox.history.records().map(\.result) == [.deletedPermanently])
  }

  @Test(arguments: [
    "Documents", "Documents/work", "documents/work", "Desktop", "Pictures/library", "Movies", "Music", ".ssh",
    "Library", "Library/Developer", "Library/Application Support", "Library/Mail/v10", "Library/Keychains",
    "Library/Mobile Documents/x", "Library/CloudStorage/drive",
    "Library/Developer/CoreSimulator", "Library/Developer/CoreSimulator/Devices/abc", ".android/avd",
    "Library/Containers/com.docker.docker",
  ])
  func neverDeletesProtectedFoldersOrUserData(path: String) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(path)/keep")

    for method in [CleanMethod.trash, .deletePermanently] {
      let outcome = await sandbox.cleaner()
        .clean(CleanItem(folder: sandbox.folder(path), method: method, offeredAs: .review))
      #expect([.protected, .userData].contains(outcome.refusal))
    }
    #expect(sandbox.exists("\(path)/keep"))
  }

  /// In the sandbox the process's home is a container. Protection has to be
  /// built on the person's, or their folders would not match it.
  @Test(arguments: ["Documents", "Documents/work", "Pictures", "Library/Mail"])
  func neverDeletesThePersonsDataFromTheSandbox(path: String) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(path)/kept")
    let container = sandbox.folder("Library/Containers/io.example.app/Data")
    let home = HomeFolder.resolve(isSandboxed: true, account: sandbox.home, process: container)
    let protection = Protection(home: home, userDataFolders: UserData.folders(home: home))

    #expect(throws: (any Error).self) { try protection.check(sandbox.folder(path)) }
    #expect(sandbox.exists("\(path)/kept"))
  }

  @Test func neverDeletesThroughALink() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Documents/taxes/keep")
    try sandbox.file("Projects/x")
    let link = sandbox.home.appending(path: "Projects/shortcut")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: sandbox.folder("Documents"))

    let cleaner = sandbox.cleaner()
    let onLink = await cleaner.clean(CleanItem(folder: link, method: .deletePermanently, offeredAs: .review))
    let through = await cleaner.clean(
      CleanItem(folder: link.appending(path: "taxes"), method: .deletePermanently, offeredAs: .review)
    )

    #expect(onLink.refusal == .symbolicLink)
    #expect(through.refusal == .protected)
    #expect(sandbox.exists("Documents/taxes/keep"))
  }

  @Test func neverDeletesOutsideTheHomeFolder() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    let cleaner = sandbox.cleaner()

    for folder in [sandbox.home, sandbox.trash, sandbox.folder("../trash")] {
      let outcome = await cleaner.clean(CleanItem(folder: folder, method: .deletePermanently, offeredAs: .review))
      #expect(outcome.refusal != nil)
    }
    #expect(FileManager.default.fileExists(atPath: sandbox.trash.path))
  }

  @Test func neverDeletesWhereAProtectedLinkLeads() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("stuff/docs/keep")
    try FileManager.default.createSymbolicLink(
      at: sandbox.home.appending(path: "Documents"), withDestinationURL: sandbox.folder("stuff/docs")
    )

    for path in ["stuff", "stuff/docs"] {
      let outcome = await sandbox.cleaner()
        .clean(CleanItem(folder: sandbox.folder(path), method: .deletePermanently, offeredAs: .review))
      #expect(outcome.refusal == .protected)
    }
    #expect(sandbox.exists("stuff/docs/keep"))
  }

  @Test(arguments: ["Projects", "Projects/app", "Projects/app/src"])
  func neverDeletesAnUnknownFolderOfARepository(path: String) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Projects/app/.git/HEAD")
    try sandbox.file("Projects/app/src/new.swift")

    let outcome = await sandbox.cleaner()
      .clean(CleanItem(folder: sandbox.folder(path), offeredAs: .review))

    #expect(outcome.refusal == .repository)
    #expect(sandbox.exists("Projects/app/src/new.swift"))
  }

  @Test(arguments: [
    (NodeProject.Changes.none, CleanRefusal?.none),
    (.uncommitted, .changedSinceReview),
    (.unknown, .changedSinceReview),
  ])
  func looksAtTheProjectAgainBeforeRemovingItsPackages(
    changes: NodeProject.Changes, expected: CleanRefusal?
  ) async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("Projects/app/node_modules/a.js")
    let project = NodeProject(packageManager: .npm, lastActive: .distantPast, changes: changes)

    let outcome = await sandbox.cleaner(project: project).clean(
      CleanItem(folder: sandbox.folder("Projects/app/node_modules"), offeredAs: .canSweep)
    )

    #expect(outcome.refusal == expected)
    #expect(sandbox.exists("Projects/app/node_modules") == (expected != nil))
  }

  @Test func leavesEverythingWhileTheOwnerIsOpen() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(derivedData)/a")

    let outcome = await sandbox.cleaner(running: "Xcode")
      .clean(CleanItem(folder: sandbox.folder(derivedData), offeredAs: .canSweep))

    #expect(outcome.refusal?.message == CleanRefusal.appRunning("Xcode").message)
    #expect(sandbox.exists("\(derivedData)/a"))
    #expect(try sandbox.history.records().map(\.result) == [.notCleaned])
  }

  /// A deletion that stops after one file records the bytes already removed.
  @Test func aDeletionThatStopsHalfwayRecordsWhatWasRemoved() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    for name in ["a", "b", "c"] { try sandbox.file("\(derivedData)/\(name)") }
    let stopping: @Sendable (URL) throws -> Void = { folder in
      try FileManager.default.removeItem(at: folder.appending(path: "a"))
      throw CocoaError(.fileWriteNoPermission)
    }

    let outcome = await sandbox.cleaner(delete: stopping).clean(
      CleanItem(folder: sandbox.folder(derivedData), method: .deletePermanently, offeredAs: .canSweep)
    )

    #expect(outcome.refusal != nil)
    #expect(outcome.freedBytes >= 4096)
    #expect(try sandbox.history.records().map(\.freedBytes) == [outcome.freedBytes])
  }

  /// A command that frees space and then fails records the space it freed.
  @Test func aCommandThatFailsAfterFreeingSpaceRecordsIt() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file(".npm/_cacache/a")
    try sandbox.file(".npm/_cacache/b")
    let failing = CommandRunner { command, _ throws(CleanRefusal) in
      try? FileManager.default.removeItem(at: sandbox.folder(".npm/_cacache/a"))
      throw .commandFailed(command.name)
    }

    let outcome = await sandbox.cleaner(commands: failing).clean(
      CleanItem(folder: sandbox.folder(".npm/_cacache"), method: .officialCommand, offeredAs: .canSweep)
    )

    #expect(outcome.refusal == .commandFailed("npm"))
    #expect(outcome.freedBytes >= 4096)
    #expect(try sandbox.history.records().map(\.freedBytes) == [outcome.freedBytes])
  }

  @Test func runsOnlyTheCommandKnownForTheFolder() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file(".npm/_cacache/a")
    try sandbox.file("Projects/b")
    let cleaner = sandbox.cleaner()

    let known = await cleaner.clean(
      CleanItem(folder: sandbox.folder(".npm/_cacache"), method: .officialCommand, offeredAs: .canSweep)
    )
    let unknown = await cleaner.clean(
      CleanItem(folder: sandbox.folder("Projects"), method: .officialCommand, offeredAs: .review)
    )

    #expect(known.refusal == nil)
    #expect(unknown.refusal == .noOfficialCommand)
    #expect(sandbox.ran.all == ["npm"])
    #expect(sandbox.exists(".npm/_cacache/a"))
  }

  @Test func everyRuleCommandThatCanRunIsInTheFixedList() throws {
    let rules = try RuleEngine.builtInRules()
    for (id, command) in OfficialCommand.byRule {
      let written = try #require(rules.first { $0.id == id }?.command)
      #expect(written.hasPrefix(([command.name] + command.arguments.filter { $0 != "--force" }).joined(separator: " ")))
    }
  }

  @Test func removesNothingWhenTheHistoryCannotBeWritten() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(derivedData)/a")
    try FileManager.default.createDirectory(at: sandbox.history.file, withIntermediateDirectories: true)

    let outcome = await sandbox.cleaner()
      .clean(CleanItem(folder: sandbox.folder(derivedData), offeredAs: .canSweep))

    #expect(outcome.refusal == .historyUnavailable)
    #expect(sandbox.exists("\(derivedData)/a"))
  }

  /// Stop while the folder is measured answers at once and leaves every file in place.
  @Test func stopWhileMeasuringRemovesNothing() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(derivedData)/app/build.o")
    var cleaner = sandbox.cleaner()
    cleaner.isStopRequested = { true }

    let outcome = await cleaner.clean(CleanItem(folder: sandbox.folder(derivedData), offeredAs: .canSweep))

    #expect(outcome.refusal == .stoppedWhileMeasuring)
    #expect(outcome.trashedBytes == 0)
    #expect(sandbox.exists("\(derivedData)/app/build.o"))
    #expect(try sandbox.history.records().map(\.result) == [.notCleaned])
  }

  @Test func neverRemovesAsRoot() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("\(derivedData)/a")
    var cleaner = sandbox.cleaner()
    cleaner.isRoot = { true }

    let outcome = await cleaner.clean(CleanItem(folder: sandbox.folder(derivedData), offeredAs: .canSweep))

    #expect(outcome.refusal == .runningAsRoot)
    #expect(sandbox.exists("\(derivedData)/a"))
  }

  @Test func onlyCleanKitRemovesFiles() throws {
    let sources = URL(filePath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Sources", directoryHint: .isDirectory)
    let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    let removing = files.compactMap { $0 as? URL }.filter { url in
      guard url.pathExtension == "swift", let text = try? String(contentsOf: url, encoding: .utf8) else {
        return false
      }
      return ["removeItem(", "trashItem(", "unlink(", "rmdir("].contains { text.contains($0) }
    }

    // ScanIndex rebuilds its own damaged cache file. FolderRemoval clears the owner bits of read-only
    // folders (Go's module cache) before it removes them.
    #expect(Set(removing.map(\.lastPathComponent)) == ["CleanClient.swift", "ScanIndex.swift", "FolderRemoval.swift"])
  }
}
