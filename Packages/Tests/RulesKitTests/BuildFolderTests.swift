import Foundation
@testable import RulesKit
import Testing

struct BuildFolderTests {
  /// The name says nothing: any folder with these contents is one.
  @Test(arguments: ["build", "out", "tools/whatever"])
  func aQuietCleanProjectsDerivedDataCanBeSwept(path: String) throws {
    let sandbox = try BuildFolderSandbox()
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
    let sandbox = try BuildFolderSandbox()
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
    let sandbox = try BuildFolderSandbox()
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
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.derivedData("build")
    let folder = sandbox.folder("build")
    #expect(sandbox.inspector.recognize(folder) == .xcode)

    try sandbox.spoil(flaw)

    #expect(sandbox.inspector.recognize(folder) == nil)
  }

  @Test func acceptsXcodesOwnIndexOfTestRuns() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.derivedData("build")
    try sandbox.write("build/TestResults/metadata.db", "1")

    #expect(sandbox.inspector.recognize(sandbox.folder("build")) == .xcode)
  }

  /// `-derivedDataPath .` leaves the build among the project's own files.
  @Test func neverRecognizesAProjectFolderThatWasBuiltInto() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.derivedData(".")
    try sandbox.commit()

    #expect(sandbox.inspector.recognize(sandbox.project) == nil)
  }

  @Test(arguments: ["no Package.swift", "no state", "other state", "a source file"])
  func neverRecognizesALookAlikeOfSwiftPMsFolder(flaw: String) throws {
    let sandbox = try BuildFolderSandbox()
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
    let sandbox = try BuildFolderSandbox()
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
    let sandbox = try BuildFolderSandbox()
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
    let sandbox = try BuildFolderSandbox()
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
    let sandbox = try BuildFolderSandbox()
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
    let sandbox = try BuildFolderSandbox()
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
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.derivedData("build")
    try sandbox.run(["init", "-q"])
    try sandbox.run(["add", "-A"])
    try sandbox.run(["add", "-f", "build/Build/Products/Debug/App.o"])
    try sandbox.run(["commit", "-qm", "init"])

    #expect(sandbox.inspector.inspect(sandbox.folder("build")) == nil)
  }

  @Test func neverTakesTheBuildOfAnotherProject() throws {
    let sandbox = try BuildFolderSandbox()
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
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.commit()
    try sandbox.derivedData("build")
    var inspector = sandbox.inspector
    inspector.library = sandbox.root

    #expect(inspector.inspect(sandbox.folder("build")) == nil)
  }

  @Test func inAWorktreeTheProjectIsTheWorktree() throws {
    let sandbox = try BuildFolderSandbox()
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
    let sandbox = try BuildFolderSandbox()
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
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.cargo()
    let folder = sandbox.folder("target")
    #expect(sandbox.inspector.recognize(folder) == .rust)

    try sandbox.spoilCargo(flaw)

    #expect(sandbox.inspector.recognize(folder) == nil)
  }

  @Test func neverSuggestsACargoTargetCommittedToGit() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.cargo()
    try sandbox.run(["init", "-q"])
    try sandbox.run(["add", "-f", "-A"])
    try sandbox.run(["commit", "-qm", "init"])
    try sandbox.age()

    #expect(sandbox.inspector.inspect(sandbox.folder("target")) == nil)
  }

  @Test func neverSuggestsACargoProjectWithUncommittedChanges() throws {
    let sandbox = try BuildFolderSandbox()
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
    let sandbox = try BuildFolderSandbox()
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
