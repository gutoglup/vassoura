import Foundation
@testable import RulesKit
import Testing

/// Builds throwaway projects, with their build folders, in the temporary folder.
private struct Sandbox {
  let root = FileManager.default.temporaryDirectory
    .appending(path: "vassoura-build-\(UUID().uuidString)", directoryHint: .isDirectory)
  let git: Git
  var project: URL { root.appending(path: "app", directoryHint: .isDirectory) }
  var inspector: BuildFolderInspector { BuildFolderInspector(git: git) }
  static let old = Date(timeIntervalSinceNow: -200 * 86_400)

  func folder(_ path: String) -> URL { project.appending(path: path, directoryHint: .isDirectory) }

  init() throws {
    git = try #require(Git.installed())
    try write("App.xcodeproj/project.pbxproj", "1")
    try write("Package.swift", "// swift-tools-version: 6.2")
    try write("Sources/main.swift", "1")
    try write(".gitignore", "build/\n.build/\nout/\ntarget/\n")
  }

  func write(_ path: String, _ text: String) throws {
    let file = project.appending(path: path)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
  }

  func makeFolder(_ path: String) throws {
    try FileManager.default.createDirectory(at: folder(path), withIntermediateDirectories: true)
  }

  /// What `xcodebuild -derivedDataPath` leaves.
  func derivedData(_ path: String, workspace: URL? = nil) throws {
    try makeFolder("\(path)/ModuleCache.noindex")
    try write("\(path)/Build/Products/Debug/App.o", "1")
    let info: [String: Any] = [
      "WorkspacePath": (workspace ?? project.appending(path: "App.xcodeproj")).path(percentEncoded: false),
      "LastAccessedDate": Self.old,
    ]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
      .write(to: folder(path).appending(path: "info.plist"))
  }

  /// What `swift build` leaves.
  func swiftBuild(_ path: String = ".build") throws {
    try write("\(path)/workspace-state.json", #"{"object":{"dependencies":[]},"version":7}"#)
    try write("\(path)/arm64-apple-macosx/debug/App.o", "1")
    try FileManager.default.createSymbolicLink(
      atPath: folder(path).appending(path: "debug").path(percentEncoded: false),
      withDestinationPath: "arm64-apple-macosx/debug"
    )
  }

  /// Turns the project into a Cargo one, with what `cargo build` leaves in `target`.
  func cargo(_ path: String = "target") throws {
    try write("Cargo.toml", "[package]\nname = \"app\"")
    try write("Cargo.lock", "version = 4")
    let tag = "Signature: 8a477f597d28d172789f06886806bc55\n# This file is a cache directory tag created by cargo.\n"
    try write("\(path)/CACHEDIR.TAG", tag)
    try write("\(path)/.rustc_info.json", "{}")
    try write("\(path)/debug/app", "1")
    try write("\(path)/aarch64-apple-darwin/release/app", "1")
  }

  /// Turns a good Cargo target folder into a look-alike.
  func spoilCargo(_ flaw: String, path: String = "target") throws {
    let folder = folder(path)
    switch flaw {
    case "no Cargo.toml": try FileManager.default.removeItem(at: project.appending(path: "Cargo.toml"))
    case "no Cargo.lock": try FileManager.default.removeItem(at: project.appending(path: "Cargo.lock"))
    case "no tag": try FileManager.default.removeItem(at: folder.appending(path: "CACHEDIR.TAG"))
    case "other tag": try write("\(path)/CACHEDIR.TAG", "Signature: 00000000\n")
    case "a source file": try write("\(path)/main.rs", "1")
    case "an exported app": try write("\(path)/app.dmg", "1")
    case "a link":
      try FileManager.default.removeItem(at: folder)
      try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: self.folder("Sources"))
    default: try write("\(path)/notes.txt", "1")
    }
  }

  /// Turns a good derived data folder into a look-alike.
  func spoil(_ flaw: String) throws {
    let folder = folder("build")
    func remove(_ name: String) throws { try FileManager.default.removeItem(at: folder.appending(path: name)) }
    if flaw.hasPrefix("no ") && flaw != "no WorkspacePath" { return try remove(String(flaw.dropFirst(3))) }
    switch flaw {
    case "no WorkspacePath":
      try write("build/info.plist", "<plist version=\"1.0\"><dict/></plist>")
    case "not a plist": try write("build/info.plist", "{{{")
    case "Build is a file":
      try remove("Build")
      try write("build/Build", "1")
    case "linked Build":
      try remove("Build")
      try FileManager.default.createSymbolicLink(
        at: folder.appending(path: "Build"), withDestinationURL: self.folder("Sources")
      )
    case "a source file": try write("build/main.swift", "1")
    case "an exported app": try write("build/App.dmg", "1")
    case "results by hand": try write("build/TestResults/run.xcresult/Info.plist", "1")
    default: try makeFolder("build/.git")
    }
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
    // `lutimes` dates a link itself, not where it leads.
    let time = timeval(tv_sec: Int(Self.old.timeIntervalSince1970), tv_usec: 0)
    for case let url as URL in files {
      #expect(lutimes(url.path(percentEncoded: false), [time, time]) == 0)
    }
  }

  func cleanUp() {
    try? FileManager.default.removeItem(at: root)
  }
}

struct BuildFolderTests {
  /// The name says nothing: any folder with these contents is one.
  @Test(arguments: ["build", "out", "tools/whatever"])
  func aQuietCleanProjectsDerivedDataCanBeSwept(path: String) throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.write(".gitignore", "build/\nout/\ntools/\n.build/\n")
    try sandbox.commit()
    try sandbox.derivedData(path)
    try sandbox.age()

    let build = try #require(sandbox.inspector.inspect(sandbox.folder(path)))

    #expect(build.tool == .xcode)
    #expect(build.name == "app/\(path)")
    #expect(build.changes == NodeProject.Changes.none)
    #expect(build.verdict(now: .now).status == .canSweep)
    #expect(build.verdict(now: .now).ruleID == "xcode.build-folder")
  }

  @Test func aQuietCleanPackagesBuildFolderCanBeSwept() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.commit()
    try sandbox.swiftBuild()
    try sandbox.age()

    let build = try #require(sandbox.inspector.inspect(sandbox.folder(".build")))

    #expect(build.tool == .swiftPM)
    #expect(build.name == "app/.build")
    #expect(build.verdict(now: .now).status == .canSweep)
  }

  @Test func neverSuggestsAFolderForBeingCalledBuild() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.write("build/app.js", "1")
    try sandbox.write(".build/out.o", "1")
    try sandbox.commit()
    try sandbox.age()

    #expect(sandbox.inspector.recognize(sandbox.folder("build")) == nil)
    #expect(sandbox.inspector.recognize(sandbox.folder(".build")) == nil)
    #expect(sandbox.inspector.inspect(sandbox.folder("build")) == nil)
  }

  /// Each takes away one thing a derived data folder has, or adds one it hasn't.
  @Test(arguments: [
    "no info.plist", "no Build", "no ModuleCache.noindex", "no WorkspacePath", "not a plist", "Build is a file",
    "linked Build", "a source file", "an exported app", "results by hand", "a repository",
  ])
  func neverRecognizesALookAlikeOfDerivedData(flaw: String) throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.derivedData("build")
    let folder = sandbox.folder("build")
    #expect(sandbox.inspector.recognize(folder) == .xcode)

    try sandbox.spoil(flaw)

    #expect(sandbox.inspector.recognize(folder) == nil)
  }

  @Test func acceptsXcodesOwnIndexOfTestRuns() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.derivedData("build")
    try sandbox.write("build/TestResults/metadata.db", "1")

    #expect(sandbox.inspector.recognize(sandbox.folder("build")) == .xcode)
  }

  /// `-derivedDataPath .` leaves the build among the project's own files.
  @Test func neverRecognizesAProjectFolderThatWasBuiltInto() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.derivedData(".")
    try sandbox.commit()

    #expect(sandbox.inspector.recognize(sandbox.project) == nil)
  }

  @Test(arguments: ["no Package.swift", "no state", "other state", "a source file"])
  func neverRecognizesALookAlikeOfSwiftPMsFolder(flaw: String) throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.swiftBuild()
    let folder = sandbox.folder(".build")
    #expect(sandbox.inspector.recognize(folder) == .swiftPM)

    switch flaw {
    case "no Package.swift":
      try FileManager.default.removeItem(at: sandbox.project.appending(path: "Package.swift"))
    case "no state": try FileManager.default.removeItem(at: folder.appending(path: "workspace-state.json"))
    case "other state": try sandbox.write(".build/workspace-state.json", "{}")
    default: try sandbox.write(".build/notes.txt", "1")
    }

    #expect(sandbox.inspector.recognize(folder) == nil)
  }

  @Test(arguments: ["Sources/main.swift", "notes.txt"])
  func neverSuggestsAProjectWithUncommittedChanges(path: String) throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.commit()
    try sandbox.derivedData("build")
    try sandbox.swiftBuild()
    try sandbox.write(path, "changed")
    try sandbox.age()

    for folder in ["build", ".build"] {
      let build = try #require(sandbox.inspector.inspect(sandbox.folder(folder)))
      #expect(build.changes == .uncommitted)
      #expect(build.verdict(now: .now).status == .review)
    }
  }

  @Test(arguments: ["a source", "a build", "an access by Xcode"])
  func neverSuggestsAProjectWithRecentWork(work: String) throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.commit()
    try sandbox.derivedData("build")
    try sandbox.age()
    let now = [FileAttributeKey.modificationDate: Date()]
    func touch(_ path: String) throws {
      try FileManager.default.setAttributes(
        now, ofItemAtPath: sandbox.project.appending(path: path).path(percentEncoded: false)
      )
    }
    switch work {
    case "a source": try touch("Sources/main.swift")
    case "a build": try touch("build/Build")
    default:
      let info = sandbox.folder("build").appending(path: "info.plist")
      var values = try #require(NSDictionary(contentsOf: info) as? [String: Any])
      values["LastAccessedDate"] = Date()
      try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0).write(to: info)
      try touch("build/info.plist")
    }

    let build = try #require(sandbox.inspector.inspect(sandbox.folder("build")))

    #expect(build.verdict(now: .now).status == .review)
  }

  /// Another build folder is not work on the project.
  @Test func theDatesOfOtherBuildFoldersDoNotCount() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.commit()
    try sandbox.derivedData("build")
    try sandbox.swiftBuild()
    try sandbox.age()
    try sandbox.write(".build/arm64-apple-macosx/debug/fresh.o", "new")

    let build = try #require(sandbox.inspector.inspect(sandbox.folder("build")))

    #expect(build.verdict(now: .now).status == .canSweep)
  }

  @Test func neverSuggestsWhatGitCannotConfirm() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.derivedData("build")
    try sandbox.age()

    let untracked = try #require(sandbox.inspector.inspect(sandbox.folder("build")))
    let withoutGit = try #require(BuildFolderInspector(git: nil).inspect(sandbox.folder("build")))

    #expect(untracked.changes == .notTracked)
    #expect(withoutGit.changes == .unknown)
    #expect([untracked, withoutGit].map { $0.verdict(now: .now).status } == [.review, .review])
  }

  @Test func neverSuggestsAProjectThatAnOuterRepositoryIgnores() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.derivedData("build")
    try sandbox.swiftBuild()
    try Data("app\n".utf8).write(to: sandbox.root.appending(path: ".gitignore"))
    _ = try sandbox.git.output(["init", "-q"], in: sandbox.root)

    for folder in ["build", ".build"] {
      #expect(sandbox.inspector.inspect(sandbox.folder(folder))?.changes == .notTracked)
    }
  }

  @Test func neverTakesCommittedFilesForBuildOutput() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.derivedData("build")
    try sandbox.run(["init", "-q"])
    try sandbox.run(["add", "-A"])
    try sandbox.run(["add", "-f", "build/Build/Products/Debug/App.o"])
    try sandbox.run(["commit", "-qm", "init"])

    #expect(sandbox.inspector.inspect(sandbox.folder("build")) == nil)
  }

  @Test func neverTakesTheBuildOfAnotherProject() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    let elsewhere = sandbox.root.appending(path: "other/App.xcodeproj", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
    try sandbox.commit()

    for workspace in [elsewhere, sandbox.project.appending(path: "Gone.xcodeproj")] {
      try sandbox.derivedData("build", workspace: workspace)
      #expect(sandbox.inspector.inspect(sandbox.folder("build")) == nil)
    }
  }

  @Test func neverLooksInsideTheLibrary() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.commit()
    try sandbox.derivedData("build")
    var inspector = sandbox.inspector
    inspector.library = sandbox.root

    #expect(inspector.inspect(sandbox.folder("build")) == nil)
  }

  @Test func inAWorktreeTheProjectIsTheWorktree() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.commit()
    try sandbox.run(["worktree", "add", "-q", "../feature"])
    let worktree = sandbox.root.appending(path: "feature", directoryHint: .isDirectory)
    let project = worktree.appending(path: "App.xcodeproj")
    try sandbox.derivedData("../feature/build", workspace: project)
    try sandbox.age()

    let build = try #require(sandbox.inspector.inspect(worktree.appending(path: "build")))

    #expect(build.name == "feature/build")
    #expect(build.verdict(now: .now).status == .canSweep)
  }

  @Test func aQuietCleanCargoTargetCanBeSwept() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.cargo()
    try sandbox.commit()
    try sandbox.age()

    let target = try #require(sandbox.inspector.inspect(sandbox.folder("target")))

    #expect(target.tool == .rust)
    #expect(target.name == "app/target")
    #expect(target.verdict(now: .now).status == .canSweep)
  }

  /// The name says nothing: a folder named `target` without Cargo's evidence is not one.
  @Test(arguments: [
    "no Cargo.toml", "no Cargo.lock", "no tag", "other tag", "a source file", "an exported app", "a link",
    "a file of its own",
  ])
  func neverRecognizesALookAlikeOfCargosTarget(flaw: String) throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.cargo()
    let folder = sandbox.folder("target")
    #expect(sandbox.inspector.recognize(folder) == .rust)

    try sandbox.spoilCargo(flaw)

    #expect(sandbox.inspector.recognize(folder) == nil)
  }

  @Test func neverSuggestsACargoTargetCommittedToGit() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.cargo()
    try sandbox.run(["init", "-q"])
    try sandbox.run(["add", "-f", "-A"])
    try sandbox.run(["commit", "-qm", "init"])
    try sandbox.age()

    #expect(sandbox.inspector.inspect(sandbox.folder("target")) == nil)
  }

  @Test func neverSuggestsACargoProjectWithUncommittedChanges() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.cargo()
    try sandbox.commit()
    try sandbox.age()
    try sandbox.write("src/main.rs", "fn main() {}")

    let target = try #require(sandbox.inspector.inspect(sandbox.folder("target")))
    #expect(target.changes == .notTracked || target.changes == .uncommitted)
    #expect(target.verdict(now: .now).status == .review)
  }

  @Test func neverSuggestsACargoProjectWithRecentWork() throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.cargo()
    try sandbox.commit()
    try sandbox.age()
    try sandbox.write("src/main.rs", "fn main() {}")
    try sandbox.run(["add", "-A"])
    try sandbox.run(["commit", "-qm", "work"])

    let target = try #require(sandbox.inspector.inspect(sandbox.folder("target")))
    #expect(target.verdict(now: .now).status == .review)
  }
}
