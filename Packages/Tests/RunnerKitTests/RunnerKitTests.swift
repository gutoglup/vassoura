import Foundation
@testable import RunnerKit
import Testing

private func temporaryFolder() throws -> URL {
  let folder = URL.temporaryDirectory.appending(path: "runner-\(UUID().uuidString)", directoryHint: .isDirectory)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  return folder
}

struct RunnerKitTests {
  @Test func readsTheSettingsWithAByteOrderMark() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let json = #"{"agentName":"mini","gitHubUrl":"https://github.com/example/app","workFolder":"_work"}"#
    try (Data([0xEF, 0xBB, 0xBF]) + Data(json.utf8)).write(to: folder.appending(path: ".runner"))

    let runner = try #require(Runner.read(folder))

    #expect(runner.name == "mini")
    #expect(runner.workFolder.lastPathComponent == "_work")
    #expect(Runner.read(folder.appending(path: "nowhere")) == nil)
  }

  @Test func findsTheFolderOfAListener() {
    let folder = Runner.folder(ofCommand: "/opt/my runner/bin.2.319.1/Runner.Listener run")
    #expect(folder?.path(percentEncoded: false) == "/opt/my runner/")
    #expect(Runner.folder(ofCommand: "/opt/r/bin/Runner.Listener")?.path() == "/opt/r/")
    #expect(Runner.folder(ofCommand: "./bin/Runner.Listener run") == nil)
    #expect(Runner.folder(ofCommand: "grep Runner.Listener") == nil)
  }

  @Test func pairsTheNotesAndSkipsWhatItCannotRead() {
    let jobs = JobHooks.jobs(log: """
      started\t100\texample/app\t1-1-build-mini
      garbage
      started\t200\texample/web\t2-1-test-mini
      completed\t300\texample/app\t1-1-build-mini
      """)

    #expect(jobs.map(\.repository) == ["example/app", "example/web"])
    #expect(jobs.map(\.endedAt) == [Date(timeIntervalSince1970: 300), nil])
    #expect(RepositoryJobs.grouped(jobs).map(\.repository) == ["example/web", "example/app"])
  }

  /// Runs the real scripts the way the runner does, with `bash -e`.
  @Test func theScriptsLeaveANoteAndNeverFail() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let hooks = JobHooks(folder: folder.appending(path: "it's here", directoryHint: .isDirectory))
    #expect(!hooks.areCreated)
    try hooks.create()
    #expect(hooks.areCreated)

    func run(_ name: String) throws -> Int32 {
      let process = Process()
      process.executableURL = URL(filePath: "/bin/bash")
      process.arguments = ["-e", hooks.scripts.appending(path: name).path(percentEncoded: false)]
      process.environment = ["GITHUB_REPOSITORY": "example/app", "GITHUB_RUN_ID": "7", "PATH": "/bin:/usr/bin"]
      try process.run()
      process.waitUntilExit()
      return process.terminationStatus
    }

    #expect(try run("job-started.sh") == 0)
    #expect(try run("job-completed.sh") == 0)
    #expect(hooks.jobs().map(\.repository) == ["example/app"])
    #expect(hooks.jobs().first?.endedAt != nil)

    // The note can't be written: the job still goes on.
    try FileManager.default.removeItem(at: hooks.log)
    try FileManager.default.createDirectory(at: hooks.log, withIntermediateDirectories: false)
    #expect(try run("job-started.sh") == 0)
  }

  /// What is pasted into Terminal writes the same files the app would.
  @Test(arguments: ["/bin/zsh", "/bin/bash"])
  func theCommandToCopyCreatesTheSameScripts(shell: String) throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let hooks = JobHooks(folder: folder.appending(path: "it's $HOME here", directoryHint: .isDirectory))

    let process = Process()
    process.executableURL = URL(filePath: shell)
    process.arguments = ["-c", hooks.setupCommand]
    try process.run()
    process.waitUntilExit()

    #expect(process.terminationStatus == 0)
    #expect(hooks.areCreated)
    for (name, event) in [("job-started.sh", "started"), ("job-completed.sh", "completed")] {
      let written = try String(contentsOf: hooks.scripts.appending(path: name), encoding: .utf8)
      #expect(written == hooks.script(event))
    }
  }

  @Test func theScriptsNeverDelete() {
    let hooks = JobHooks.standard
    for event in ["started", "completed"] {
      #expect(!hooks.script(event).contains(/\b(rm|rmdir|unlink|trash|find)\b/))
    }
  }
}
