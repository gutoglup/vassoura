import Foundation
@testable import RulesKit
import Testing

/// Builds throwaway projects in the temporary folder.
private struct Sandbox {
  let root = FileManager.default.temporaryDirectory
    .appending(path: "vassoura-node-\(UUID().uuidString)", directoryHint: .isDirectory)
  let git: Git
  var project: URL { root.appending(path: "app", directoryHint: .isDirectory) }
  var nodeModules: URL { project.appending(path: "node_modules", directoryHint: .isDirectory) }
  var inspector: NodeProjectInspector { NodeProjectInspector(git: git) }
  static let old = Date(timeIntervalSinceNow: -200 * 86_400)

  init() throws {
    git = try #require(Git.installed())
    try write("package.json", "{}")
    try write("package-lock.json", "{}")
    try write("src/index.js", "1")
    try write(".gitignore", "node_modules\n")
    try write("node_modules/left-pad/index.js", "1")
  }

  func write(_ path: String, _ text: String) throws {
    let file = project.appending(path: path)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
  }

  func commit() throws {
    try run(["init", "-q"])
    try run(["add", "-A"])
    try run(["commit", "-qm", "init"])
  }

  func run(_ arguments: [String]) throws {
    _ = try git.output(
      arguments, in: project,
      overrides: ["user.name=t", "user.email=t@example.com", "commit.gpgsign=false"]
    )
  }

  /// Makes everything, git's files included, look untouched for months.
  func age() throws {
    let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
    for case let url as URL in files {
      try FileManager.default.setAttributes(
        [.modificationDate: Self.old], ofItemAtPath: url.path(percentEncoded: false)
      )
    }
  }

  /// Every path with its date and contents.
  func snapshot() throws -> [String] {
    let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
    return files.compactMap { $0 as? URL }.map { url in
      let path = url.path(percentEncoded: false)
      let date = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
      return "\(path) \(date?.timeIntervalSince1970 ?? 0) \((try? Data(contentsOf: url))?.hashValue ?? 0)"
    }
    .sorted()
  }

  func cleanUp() {
    try? FileManager.default.removeItem(at: root)
  }
}

struct NodeProjectTests {
  @Test func aQuietCleanProjectCanBeSwept() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.commit()
    try sandbox.age()

    let project = try #require(sandbox.inspector.inspect(nodeModules: sandbox.nodeModules))

    #expect(project.packageManager == .npm)
    #expect(project.changes == NodeProject.Changes.none)
    #expect(project.verdict(now: .now).status == .canSweep)
  }

  @Test func theDateOfNodeModulesDoesNotCount() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.commit()
    try sandbox.age()
    try sandbox.write("node_modules/fresh.js", "new")

    let project = try #require(sandbox.inspector.inspect(nodeModules: sandbox.nodeModules))

    #expect(abs(try #require(project.lastActive).timeIntervalSince(Sandbox.old)) < 1)
  }

  @Test func neverSuggestsAProjectWithUncommittedChanges() throws {
    for path in ["src/index.js", "notes.txt"] {
      let sandbox = try Sandbox()
      defer { sandbox.cleanUp() }
      try sandbox.commit()
      try sandbox.write(path, "changed")
      try sandbox.age()

      let project = try #require(sandbox.inspector.inspect(nodeModules: sandbox.nodeModules))

      #expect(project.changes == .uncommitted)
      #expect(project.verdict(now: .now).status == .review)
    }
  }

  @Test func neverSuggestsWhatGitCannotConfirm() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.age()

    let untracked = try #require(sandbox.inspector.inspect(nodeModules: sandbox.nodeModules))
    let withoutGit = try #require(NodeProjectInspector(git: nil).inspect(nodeModules: sandbox.nodeModules))

    #expect(untracked.changes == .notTracked)
    #expect(withoutGit.changes == .unknown)
    #expect([untracked, withoutGit].map { $0.verdict(now: .now).status } == [.review, .review])
  }

  @Test func neverSuggestsAProjectThatAnOuterRepositoryIgnores() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try Data("app\n".utf8).write(to: sandbox.root.appending(path: ".gitignore"))
    _ = try sandbox.git.output(["init", "-q"], in: sandbox.root)

    let project = try #require(sandbox.inspector.inspect(nodeModules: sandbox.nodeModules))

    #expect(project.changes == .notTracked)
  }

  @Test func neverRunsProgramsNamedByTheRepository() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.commit()
    let marker = sandbox.root.appending(path: "ran")
    let script = "touch \(marker.path(percentEncoded: false))"
    try sandbox.write(".git/info/attributes", "*.js filter=evil\n")
    try sandbox.run(["config", "filter.evil.clean", "\(script); cat"])
    try sandbox.run(["config", "core.fsmonitor", script])
    // A new date makes git look at the content again.
    try sandbox.age()

    _ = sandbox.inspector.inspect(nodeModules: sandbox.nodeModules)

    #expect(!FileManager.default.fileExists(atPath: marker.path(percentEncoded: false)))
  }

  @Test func neverDeletesOrChangesAnything() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.commit()
    try sandbox.age()
    let before = try sandbox.snapshot()

    _ = sandbox.inspector.inspect(nodeModules: sandbox.nodeModules)

    #expect(try sandbox.snapshot() == before)
  }

  @Test func aFolderWithoutAPackageFileIsNotAProject() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try FileManager.default.removeItem(at: sandbox.project.appending(path: "package.json"))

    #expect(sandbox.inspector.inspect(nodeModules: sandbox.nodeModules) == nil)
  }

  @Test(arguments: [
    (10.0, NodeProject.PackageManager.npm as NodeProject.PackageManager?, FolderVerdict.Status.review),
    (31.0, .pnpm, .canSweep),
    (31.0, nil, .review),
  ])
  func offersOnlyQuietProjectsWithALockfile(
    daysAgo: Double, manager: NodeProject.PackageManager?, expected: FolderVerdict.Status
  ) {
    let now = Date(timeIntervalSinceReferenceDate: 100_000_000)
    let project = NodeProject(
      packageManager: manager, lastActive: now.addingTimeInterval(-86_400 * daysAgo), changes: .none
    )

    #expect(project.verdict(now: now).status == expected)
  }
}
