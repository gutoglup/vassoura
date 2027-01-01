import Foundation
@testable import RulesKit
import Testing

/// Next.js builds, as `next build` leaves them in `.next`.
extension BuildFolderSandbox {
  /// Turns the project into a Next.js one, with what `next build` leaves in `.next`.
  func nextApp(_ path: String = ".next") throws {
    try write("package.json", #"{"dependencies":{"next":"15.0.0","react":"19.0.0"}}"#)
    try write("package-lock.json", "{}")
    try write(".gitignore", ".next/\n")
    try write("\(path)/BUILD_ID", "abc123")
    try write("\(path)/routes-manifest.json", "{}")
    try write("\(path)/static/chunks/main.js", "1")
    try write("\(path)/server/app/page.js", "1")
  }

  /// Turns a good `.next` folder into a look-alike.
  func spoilNext(_ flaw: String, path: String = ".next") throws {
    let folder = folder(path)
    switch flaw {
    case "no package.json": try FileManager.default.removeItem(at: project.appending(path: "package.json"))
    case "no lockfile": try FileManager.default.removeItem(at: project.appending(path: "package-lock.json"))
    case "not next":
      try write("package.json", #"{"dependencies":{"react":"19.0.0"}}"#)
    case "no BUILD_ID": try FileManager.default.removeItem(at: folder.appending(path: "BUILD_ID"))
    case "no routes": try FileManager.default.removeItem(at: folder.appending(path: "routes-manifest.json"))
    case "a source file": try write("\(path)/main.ts", "1")
    case "an exported app": try write("\(path)/App.dmg", "1")
    case "standalone copy": try write("\(path)/standalone/server.js", "1")
    case "a link":
      try FileManager.default.removeItem(at: folder)
      try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: self.folder("Sources"))
    default: try write("\(path)/notes.txt", "1")
    }
  }
}

struct NextJSBuildFolderTests {
  @Test func aQuietCleanNextBuildCanBeSwept() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.nextApp()
    try sandbox.commit()
    try sandbox.age()

    let build = try #require(sandbox.inspector.inspect(sandbox.folder(".next")))

    #expect(build.tool == .nextjs)
    #expect(build.name == "app/.next")
    #expect(build.verdict(now: .now).status == .canSweep)
    #expect(build.verdict(now: .now).ruleID == "nextjs.build-folder")
  }

  /// The name says nothing: a folder without Next.js's evidence is not its build folder.
  @Test(arguments: [
    "no package.json", "no lockfile", "not next", "no BUILD_ID", "no routes", "a source file",
    "an exported app", "standalone copy", "a link", "a file of its own",
  ])
  func neverRecognizesALookAlikeOfNextsBuildFolder(flaw: String) throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.nextApp()
    let folder = sandbox.folder(".next")
    #expect(sandbox.inspector.recognize(folder) == .nextjs)

    try sandbox.spoilNext(flaw)

    #expect(sandbox.inspector.recognize(folder) == nil)
  }

  @Test func recognizesTheBuildFolderByItsContentsNotItsName() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.nextApp("dist")

    #expect(sandbox.inspector.recognize(sandbox.folder("dist")) == .nextjs)
  }

  @Test func neverSuggestsANextBuildCommittedToGit() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.nextApp()
    try sandbox.run(["init", "-q"])
    try sandbox.run(["add", "-f", "-A"])
    try sandbox.run(["commit", "-qm", "init"])
    try sandbox.age()

    #expect(sandbox.inspector.inspect(sandbox.folder(".next")) == nil)
  }

  @Test func neverSuggestsANextProjectWithUncommittedChanges() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.nextApp()
    try sandbox.commit()
    try sandbox.age()
    try sandbox.write("app/page.tsx", "export default function Page() {}")

    let build = try #require(sandbox.inspector.inspect(sandbox.folder(".next")))
    #expect(build.changes == .notTracked || build.changes == .uncommitted)
    #expect(build.verdict(now: .now).status == .review)
  }

  @Test func neverSuggestsANextProjectWithRecentWork() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.nextApp()
    try sandbox.commit()
    try sandbox.age()
    try sandbox.write("app/page.tsx", "export default function Page() {}")
    try sandbox.run(["add", "-A"])
    try sandbox.run(["commit", "-qm", "work"])

    let build = try #require(sandbox.inspector.inspect(sandbox.folder(".next")))
    #expect(build.verdict(now: .now).status == .review)
  }
}
