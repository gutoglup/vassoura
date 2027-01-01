@testable import CleanKit
import Foundation
@testable import RulesKit
import Testing

private let build = "Projects/app/.build"

/// Removing build folders inside projects, with the real recognition.
struct BuildFolderCleanTests {
  /// A year from now, so that a project just created counts as quiet.
  private func cleaner(_ sandbox: Sandbox, git: Git, running: String? = nil) -> Cleaner {
    var cleaner = sandbox.cleaner(running: running)
    cleaner.builds = sandbox.builds(git: git)
    cleaner.now = { Date().addingTimeInterval(365 * 24 * 60 * 60) }
    return cleaner
  }

  @Test(arguments: [CleanMethod.trash, .deletePermanently])
  func removesTheBuildFolderOfAQuietProjectAndNothingElse(method: CleanMethod) async throws {
    let git = try #require(Git.installed())
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.package("Projects/app", git: git)

    let outcome = await cleaner(sandbox, git: git)
      .clean(CleanItem(folder: sandbox.folder(build), method: method, offeredAs: .canSweep))

    #expect(outcome.refusal == nil)
    #expect(!sandbox.exists(build))
    #expect(sandbox.exists("Projects/app/Package.swift"))
    #expect(sandbox.exists("Projects/app/.git"))
  }

  @Test func neverDeletesItOnceTheProjectHasUncommittedWork() async throws {
    let git = try #require(Git.installed())
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.package("Projects/app", git: git)
    try sandbox.file("Projects/app/new.swift")

    let outcome = await cleaner(sandbox, git: git)
      .clean(CleanItem(folder: sandbox.folder(build), offeredAs: .canSweep))

    #expect(outcome.refusal == .changedSinceReview)
    #expect(sandbox.exists("\(build)/workspace-state.json"))
  }

  /// Something was put there since the review, so it is no longer a build folder.
  @Test(arguments: [FolderVerdict.Status.canSweep, .review])
  func neverDeletesALookAlike(offeredAs: FolderVerdict.Status) async throws {
    let git = try #require(Git.installed())
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.package("Projects/app", git: git)
    try sandbox.file("\(build)/notes.txt")
    try sandbox.file("Projects/app/build/release.dmg")

    for folder in [build, "Projects/app/build"] {
      for method in [CleanMethod.trash, .deletePermanently] {
        let outcome = await cleaner(sandbox, git: git)
          .clean(CleanItem(folder: sandbox.folder(folder), method: method, offeredAs: offeredAs))
        #expect(outcome.refusal == (offeredAs == .canSweep ? .changedSinceReview : .repository))
      }
    }
    #expect(sandbox.exists("\(build)/notes.txt"))
    #expect(sandbox.exists("Projects/app/build/release.dmg"))
  }

  @Test func neverDeletesItWhileABuildIsRunning() async throws {
    let git = try #require(Git.installed())
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.package("Projects/app", git: git)
    var cleaner = cleaner(sandbox, git: git)
    cleaner.apps = RunningApps { $0 == "swiftpm.build-folder" ? "Swift Package Manager" : nil }

    let outcome = await cleaner.clean(CleanItem(folder: sandbox.folder(build), offeredAs: .canSweep))

    #expect(outcome.refusal == .appRunning("Swift Package Manager"))
    #expect(sandbox.exists("\(build)/workspace-state.json"))
  }

  /// "Move to Trash" in Folders: no rule knows the folder, so its contents must
  /// say whose work holds it back, also when it is somewhere inside the pick.
  @Test(arguments: ["stuff/app/.build", "stuff"])
  func neverMovesAPickedBuildFolderWhileABuildIsRunning(picked: String) async throws {
    let git = try #require(Git.installed())
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file("stuff/app/Package.swift")
    try sandbox.file("stuff/app/.build/workspace-state.json")
    try Data(#"{"object":{},"version":7}"#.utf8)
      .write(to: sandbox.home.appending(path: "stuff/app/.build/workspace-state.json"))
    var cleaner = cleaner(sandbox, git: git)
    let quiet = try await cleaner.review(sandbox.folder(picked), scanRoot: sandbox.home, offeredAs: .review)
    cleaner.apps = RunningApps { $0 == "swiftpm.build-folder" ? "Swift Package Manager" : nil }

    await #expect(throws: CleanRefusal.appRunning("Swift Package Manager")) {
      try await cleaner.review(sandbox.folder(picked), scanRoot: sandbox.home, offeredAs: .review)
    }
    // A build that started after the confirmation.
    let outcome = await cleaner.trash(quiet)

    #expect(outcome.refusal == .appRunning("Swift Package Manager"))
    #expect(sandbox.exists("stuff/app/.build/workspace-state.json"))
  }

  /// Picked by hand in a repository, it moves only after the person is told.
  @Test(arguments: [FolderVerdict.Status.canSweep, .review])
  func movesAPickedBuildFolderInsideARepositoryAfterSayingSo(offeredAs: FolderVerdict.Status) async throws {
    let git = try #require(Git.installed())
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.package("Projects/app", git: git)
    let cleaner = cleaner(sandbox, git: git)

    let review = try await cleaner.review(sandbox.folder(build), scanRoot: sandbox.home, offeredAs: offeredAs)
    #expect(review.isInRepository)
    #expect(await cleaner.trash(review).refusal == nil)
    #expect(!sandbox.exists(build))
    #expect(sandbox.exists("Projects/app/Package.swift"))
  }

  @Test(arguments: [
    "/usr/bin/swift-build -c release", "swift-test", "/Applications/Xcode.app/usr/bin/swift build",
  ])
  func aSwiftBuildHoldsBackItsFolder(command: String) {
    let processes = ProcessList(entries: { [.init(userID: getuid(), name: "swift", command: command)] })
    let apps = RunningApps.live(processes: processes)

    #expect(apps.owner("swiftpm.build-folder") == "Swift Package Manager")
    #expect(apps.owner("node_modules") == nil)
  }

  /// A Go build or a pip install may be reading the cache that is about to go.
  @Test func aGoBuildOrAPipInstallHoldsBackItsCache() {
    let processes = ProcessList(entries: { [
      .init(userID: getuid(), name: "go", command: "/opt/homebrew/bin/go build ./..."),
      .init(userID: getuid(), name: "python3", command: "/usr/bin/python3 -m pip install requests"),
    ] })
    let apps = RunningApps.live(processes: processes)

    #expect(apps.owner("go.modcache") == "Go")
    #expect(apps.owner("go.build") == "Go")
    #expect(apps.owner("pip.cache") == "pip")
    #expect(apps.owner("uv.cache") == nil)
  }

  /// A model server that is running may be reading the models it serves.
  @Test func aRunningModelServerHoldsBackItsModels() {
    let processes = ProcessList(entries: { [
      .init(userID: getuid(), name: "ollama", command: "/Applications/Ollama.app/Contents/Resources/ollama serve"),
    ] })
    let apps = RunningApps.live(processes: processes)

    #expect(apps.owner("ollama.models") == "Ollama")
    #expect(apps.owner("huggingface.hub") == nil)
  }
}
