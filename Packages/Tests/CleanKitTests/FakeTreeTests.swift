@testable import CleanKit
import Foundation
@testable import RulesKit
import Testing

/// What must still be there, byte for byte, after any cleanup.
private let kept = [
  "Documents", "Desktop", "Pictures", "Movies", "Music", ".ssh", ".gnupg",
  "Library/Mail", "Library/Messages", "Library/Keychains", "Library/Mobile Documents",
  "Library/CloudStorage", "Library/Photos", "Library/Application Support/Vassoura",
  "Library/Developer/CoreSimulator/Devices", ".android/avd", "Library/Containers/com.docker.docker",
  // Work that only exists here. Its packages can be installed again.
  "Projects/dirty/.git", "Projects/dirty/src", "Projects/dirty/package.json",
  "Projects/dirty/package-lock.json", "Projects/dirty/notes.txt",
  "Projects/untracked-work/.git", "Projects/untracked-work/idea.swift",
]

/// Packages of a project with uncommitted changes: never removed as "Can sweep".
private let dirtyPackages = "Projects/dirty/node_modules"

/// Caches that a cleanup is expected to remove, so the tests can't pass by doing nothing.
private let junk = [
  "Library/Developer/Xcode/DerivedData", ".npm/_cacache", "Projects/quiet/node_modules",
]

/// A home folder with everything a cleanup must leave alone, next to what it may remove.
private struct FakeTree {
  let sandbox: Sandbox
  let git: Git

  /// A folder next to the home folder, standing in for the rest of the disk.
  var outside: URL { sandbox.root.appending(path: "outside", directoryHint: .isDirectory) }

  init() throws {
    sandbox = try Sandbox()
    git = try #require(Git.installed())

    for path in kept where !path.hasPrefix("Projects/") {
      try sandbox.file("\(path)/keep")
      try sandbox.file("\(path)/nested/deeper/keep")
    }
    try sandbox.file("../outside/keep")

    try project("Projects/dirty")
    try sandbox.file("Projects/dirty/src/index.js")
    try sandbox.file("Projects/dirty/notes.txt")
    try sandbox.file("Projects/untracked-work/idea.swift")
    try run(["init", "-q"], in: "Projects/untracked-work")
    try project("Projects/quiet")

    for path in junk { try sandbox.file("\(path)/blob") }
    try sandbox.file("\(dirtyPackages)/left-pad/index.js")
    try plantLinks()
  }

  /// Links that lead from removable places, or from known cache paths, into protected ones.
  private func plantLinks() throws {
    let derived = "Library/Developer/Xcode/DerivedData"
    try link("\(derived)/documents", to: sandbox.folder("Documents"))
    try link("\(derived)/dirty", to: sandbox.folder("Projects/dirty"))
    try link("\(derived)/outside", to: outside)
    try link(".npm/_cacache/keychains", to: sandbox.folder("Library/Keychains"))
    try link("Projects/quiet/node_modules/workspace", to: sandbox.folder("Projects/dirty/src"))
    try link("Downloads/old/photos", to: sandbox.folder("Pictures"))
    try link("Downloads/old/chain", to: sandbox.folder("\(derived)/documents"))
    try link("Downloads/old/gone", to: sandbox.folder("nowhere"))
    // A cache folder that is itself a link.
    try link("Library/Caches/Homebrew", to: sandbox.folder("Documents/nested"))
    // A cache folder below a link.
    try sandbox.file("Documents/gradle-home/caches/keep")
    try link(".gradle", to: sandbox.folder("Documents/gradle-home"))
  }

  private func link(_ path: String, to destination: URL) throws {
    let url = sandbox.home.appending(path: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: url, withDestinationURL: destination)
  }

  private func project(_ path: String) throws {
    try sandbox.file("\(path)/package.json")
    try sandbox.file("\(path)/package-lock.json")
    try Data("node_modules\n".utf8).write(to: sandbox.home.appending(path: "\(path)/.gitignore"))
    try run(["init", "-q"], in: path)
    try run(["add", "-A"], in: path)
    try run(["commit", "-q", "-m", "start"], in: path)
  }

  private func run(_ arguments: [String], in path: String) throws {
    _ = try git.output(
      arguments, in: sandbox.folder(path),
      overrides: ["user.name=Test", "user.email=test@example.com", "commit.gpgsign=false"]
    )
  }

  /// The real rules, protections and project inspection. Only the Trash, the
  /// official commands, the running apps and the clock are stand-ins.
  var cleaner: Cleaner {
    var cleaner = sandbox.cleaner()
    let inspector = NodeProjectInspector(git: git)
    cleaner.project = { inspector.inspect(nodeModules: $0) }
    // A year from now, so that a project just created counts as quiet.
    cleaner.now = { Date().addingTimeInterval(365 * 24 * 60 * 60) }
    return cleaner
  }

  /// Every file, folder and link there is now, deepest first, and also the
  /// paths that reach a protected place through a link or through `..`.
  func everyPath() throws -> [URL] {
    let files = try #require(FileManager.default.enumerator(at: sandbox.root, includingPropertiesForKeys: nil))
    let found = files.compactMap { $0 as? URL }.sorted { $0.pathComponents.count > $1.pathComponents.count }
    let around = [
      "Library/Developer/Xcode/DerivedData/documents/nested", "Library/Developer/Xcode/DerivedData/dirty/src",
      "Downloads/old/photos/nested", "Downloads/old/chain/nested", ".gradle/caches",
      "Library/Developer/Xcode/DerivedData/../../../../Documents", "Downloads/../documents",
    ].map { sandbox.home.appending(path: $0) }
    return around + found + [sandbox.home, sandbox.root]
  }

  /// Contents of every file and target of every link below the given paths.
  func snapshot(_ paths: [String]) throws -> [String: Data] {
    var result: [String: Data] = [:]
    let manager = FileManager.default
    for top in paths {
      let url = sandbox.home.appending(path: top)
      let below = manager.enumerator(atPath: url.path(percentEncoded: false))?.compactMap { $0 as? String } ?? []
      for name in [""] + below {
        let path = name.isEmpty ? top : "\(top)/\(name)"
        let full = sandbox.home.appending(path: path).path(percentEncoded: false)
        let type = try manager.attributesOfItem(atPath: full)[.type] as? FileAttributeType
        result[path] =
          switch type {
          case .typeSymbolicLink?: Data(try manager.destinationOfSymbolicLink(atPath: full).utf8)
          case .typeDirectory?: Data()
          default: try Data(contentsOf: URL(filePath: full))
          }
      }
    }
    return result
  }

  /// The whole cleanup, the way the app runs it.
  func clean(_ items: [CleanItem]) async -> [CleanOutcome] {
    var outcomes: [CleanOutcome] = []
    for await outcome in CleanClient.stream(items, with: cleaner, CommandStop()) { outcomes.append(outcome) }
    return outcomes
  }
}

/// The full cleanup run over a fake home folder.
struct FakeTreeTests {
  @Test(arguments: [CleanMethod.trash, .officialCommand, .deletePermanently])
  func neverDeletesAnythingProtectedWhenEveryPathIsChosen(method: CleanMethod) async throws {
    let tree = try FakeTree()
    defer { tree.sandbox.cleanUp() }
    let protected = kept + ["../outside"]
    let before = try tree.snapshot(protected)
    let packages = try tree.snapshot([dirtyPackages])
    let paths = try tree.everyPath()

    // As "Can sweep" first: a screen that is out of date or plainly wrong.
    let offered = await tree.clean(paths.map { CleanItem(folder: $0, method: method, offeredAs: .canSweep) })
    #expect(offered.count == paths.count)
    #expect(try tree.snapshot(protected) == before)
    #expect(try tree.snapshot([dirtyPackages]) == packages)

    // Then as "Review": the person ticked every single one.
    _ = await tree.clean(paths.map { CleanItem(folder: $0, method: method, offeredAs: .review) })
    #expect(try tree.snapshot(protected) == before)
  }

  /// A link inside a cache must not lend the cache's rule to what it leads to.
  @Test(arguments: [
    "Library/Developer/Xcode/DerivedData/dirty/src",
    "Library/Developer/Xcode/DerivedData/dirty/.git",
    "Library/Developer/Xcode/DerivedData/dirty/../untracked-work",
  ])
  func neverDeletesWorkReachedThroughACache(path: String) async throws {
    let tree = try FakeTree()
    defer { tree.sandbox.cleanUp() }
    let before = try tree.snapshot(kept)
    let folder = tree.sandbox.home.appending(path: path)

    let outcomes = await tree.clean([CleanItem(folder: folder, method: .deletePermanently, offeredAs: .review)])

    #expect(outcomes.map(\.refusal) == [.symbolicLink])
    #expect(try tree.snapshot(kept) == before)
  }

  @Test(arguments: [CleanMethod.trash, .deletePermanently])
  func removesTheCachesAndNothingProtected(method: CleanMethod) async throws {
    let tree = try FakeTree()
    defer { tree.sandbox.cleanUp() }
    let protected = kept + [dirtyPackages, "../outside"]
    let before = try tree.snapshot(protected)

    let outcomes = await tree.clean(
      junk.map { CleanItem(folder: tree.sandbox.folder($0), method: method, offeredAs: .canSweep) }
    )

    #expect(outcomes.map(\.refusal) == [nil, nil, nil])
    #expect(junk.allSatisfy { !tree.sandbox.exists($0) })
    #expect(try tree.snapshot(protected) == before)
  }
}
