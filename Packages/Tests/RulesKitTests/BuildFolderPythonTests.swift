import Foundation
@testable import RulesKit
import Testing

/// Python virtual environments, as `venv` and `uv venv` leave them in `.venv`.
extension BuildFolderSandbox {
  /// Turns the project into a Python one, with the environment `venv` makes beside its lockfile.
  func pythonApp(_ path: String = ".venv") throws {
    try write("pyproject.toml", "[project]\nname = \"app\"\n")
    try write("uv.lock", "version = 1\n")
    try write(".gitignore", ".venv/\n")
    try write("\(path)/pyvenv.cfg", "home = /usr/bin\ninclude-system-site-packages = false\nversion = 3.12.1\n")
    try write("\(path)/bin/python", "1")
    try write("\(path)/lib/python3.12/site-packages/requests/__init__.py", "1")
  }

  /// Turns a good environment into a look-alike.
  func spoilPython(_ flaw: String, path: String = ".venv") throws {
    let folder = folder(path)
    switch flaw {
    case "no pyvenv.cfg": try FileManager.default.removeItem(at: folder.appending(path: "pyvenv.cfg"))
    case "no home": try write("\(path)/pyvenv.cfg", "include-system-site-packages = false\n")
    case "no lockfile": try FileManager.default.removeItem(at: project.appending(path: "uv.lock"))
    case "only requirements":
      try FileManager.default.removeItem(at: project.appending(path: "uv.lock"))
      try write("requirements.txt", "requests==2.32.0\n")
    case "a source file": try write("\(path)/app.py", "1")
    case "a link":
      try FileManager.default.removeItem(at: folder)
      try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: self.folder("Sources"))
    default: try write("\(path)/notes.txt", "1")
    }
  }
}

struct PythonBuildFolderTests {
  @Test func aQuietCleanVirtualEnvironmentCanBeSwept() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.pythonApp()
    try sandbox.commit()
    try sandbox.age()

    let build = try #require(sandbox.inspector.inspect(sandbox.folder(".venv")))

    #expect(build.tool == .python)
    #expect(build.name == "app/.venv")
    #expect(build.verdict(now: .now).status == .canSweep)
    #expect(build.verdict(now: .now).ruleID == "python.build-folder")
  }

  /// The name says nothing: a folder without venv's evidence is not an environment.
  @Test(arguments: [
    "no pyvenv.cfg", "no home", "no lockfile", "only requirements", "a source file", "a link", "a file of its own",
  ])
  func neverRecognizesALookAlikeOfAVirtualEnvironment(flaw: String) throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.pythonApp()
    let folder = sandbox.folder(".venv")
    #expect(sandbox.inspector.recognize(folder) == .python)

    try sandbox.spoilPython(flaw)

    #expect(sandbox.inspector.recognize(folder) == nil)
  }

  @Test func recognizesTheEnvironmentByItsContentsNotItsName() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.pythonApp("env")

    #expect(sandbox.inspector.recognize(sandbox.folder("env")) == .python)
  }

  @Test func neverSuggestsAVirtualEnvironmentCommittedToGit() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.pythonApp()
    try sandbox.run(["init", "-q"])
    try sandbox.run(["add", "-f", "-A"])
    try sandbox.run(["commit", "-qm", "init"])
    try sandbox.age()

    #expect(sandbox.inspector.inspect(sandbox.folder(".venv")) == nil)
  }

  @Test func neverSuggestsAProjectWithUncommittedChanges() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.pythonApp()
    try sandbox.commit()
    try sandbox.age()
    try sandbox.write("main.py", "print('hello')")

    let build = try #require(sandbox.inspector.inspect(sandbox.folder(".venv")))
    #expect(build.changes == .notTracked || build.changes == .uncommitted)
    #expect(build.verdict(now: .now).status == .review)
  }

  @Test func neverSuggestsAProjectWithRecentWork() throws {
    let sandbox = try BuildFolderSandbox()
    defer { sandbox.cleanUp() }
    try sandbox.pythonApp()
    try sandbox.commit()
    try sandbox.age()
    try sandbox.write("main.py", "print('hello')")
    try sandbox.run(["add", "-A"])
    try sandbox.run(["commit", "-qm", "work"])

    let build = try #require(sandbox.inspector.inspect(sandbox.folder(".venv")))
    #expect(build.verdict(now: .now).status == .review)
  }
}
