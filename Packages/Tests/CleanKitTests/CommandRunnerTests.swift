@testable import CleanKit
import Foundation
import Testing

/// A shell script standing in for a tool, in a folder of its own.
private struct FakeTool {
  let folder = FileManager.default.temporaryDirectory
    .appending(path: "vassoura-tool-\(UUID().uuidString)", directoryHint: .isDirectory)
  let command = OfficialCommand(name: "tool", arguments: [])

  init(_ script: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let tool = folder.appending(path: "tool")
    try Data("#!/bin/sh\n\(script)\n".utf8).write(to: tool)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path(percentEncoded: false))
  }

  /// What running it is refused with, if anything.
  func run(
    timeLimit: Duration = .seconds(30), isStopRequested: @Sendable () -> Bool = { false }
  ) -> CleanRefusal? {
    let runner = CommandRunner.live(
      home: folder, folders: [folder.path(percentEncoded: false)], timeLimit: timeLimit, grace: .milliseconds(500)
    )
    do throws(CleanRefusal) {
      try runner.run(command, isStopRequested)
      return nil
    } catch {
      return error
    }
  }

  /// The process the script started and wrote down, once it is gone.
  func childIsGone() throws -> Bool {
    let text = try String(contentsOf: folder.appending(path: "child"), encoding: .utf8)
    let child = try #require(pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)))
    let deadline = Date(timeIntervalSinceNow: 5)
    while kill(child, 0) == 0, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    return kill(child, 0) != 0
  }

  func cleanUp() { try? FileManager.default.removeItem(at: folder) }
}

/// Starts a child that outlives any test, notes its number and waits for it.
private let hang = #"sleep 600 & echo $! > "$HOME/child"; echo "waiting for a lock" >&2; wait"#

struct CommandRunnerTests {
  @Test func succeedsQuietly() throws {
    let tool = try FakeTool("echo warning >&2")
    defer { tool.cleanUp() }

    #expect(tool.run() == nil)
  }

  @Test(arguments: [hang, "trap '' TERM\n\(hang)"])
  func endsACommandThatNeverEndsAndWhatItStarted(script: String) throws {
    let tool = try FakeTool(script)
    defer { tool.cleanUp() }

    #expect(tool.run(timeLimit: .seconds(5)) == .commandTimedOut("tool", output: "waiting for a lock"))
    #expect(try tool.childIsGone())
  }

  @Test func endsTheCommandWhenAskedToStop() throws {
    let tool = try FakeTool(hang)
    defer { tool.cleanUp() }
    let started = tool.folder.appending(path: "child").path(percentEncoded: false)

    let refusal = tool.run { FileManager.default.fileExists(atPath: started) }

    #expect(refusal == .commandStopped("tool"))
    #expect(try tool.childIsGone())
  }

  @Test func startsNothingAfterStop() throws {
    let tool = try FakeTool(#"touch "$HOME/ran""#)
    defer { tool.cleanUp() }

    #expect(tool.run { true } == .commandStopped("tool"))
    #expect(!FileManager.default.fileExists(atPath: tool.folder.appending(path: "ran").path(percentEncoded: false)))
  }

  /// More than a pipe holds: it must be read while the command runs.
  @Test func keepsTheLastLinesOfALongError() throws {
    let tool = try FakeTool(
      #"i=0; while [ $i -lt 4000 ]; do echo "line $i of the error output" >&2; i=$((i+1)); done; exit 1"#
    )
    defer { tool.cleanUp() }
    let expected = (3995..<4000).map { "line \($0) of the error output" }.joined(separator: "\n")

    #expect(tool.run() == .commandFailed("tool", output: expected))
  }

  @Test func saysWhyWithoutSecretsOrPersonalPaths() throws {
    let tool = try FakeTool(#"echo "EACCES ${HOME%/}/.npm _authToken=abc123" >&2; exit 1"#)
    defer { tool.cleanUp() }

    #expect(tool.run() == .commandFailed("tool", output: "EACCES ~/.npm _authToken= …"))
  }

  @Test func stopReachesOnlyWhatWasAlreadyWatched() {
    let stop = CommandStop()
    let earlier = stop.watch()
    stop.stop()

    #expect(earlier())
    #expect(!stop.watch()())
  }

  @Test(arguments: [
    ("open /Users/sample/Library/x: denied", "open ~/Library/x: denied"),
    ("open /users/SAMPLE/x", "open ~/x"),
    ("open /Users/Other Person/x", "open /Users/…/x"),
    ("open /Volumes/My Disk/x", "open /Volumes/…/x"),
    ("open /private/var/folders/ab/cdef/T/x", "open /var/folders/…/T/x"),
    ("user sample can't write", "user … can't write"),
    ("GET https://me:hunter2@example.com/x failed", "GET https://…@example.com/x failed"),
    ("Authorization: Bearer abcdefgh12345", "Authorization: …"),
    ("sent Bearer abcdefgh12345 twice", "sent Bearer … twice"),
    ("bad key ghp_abcdefgh12345678", "bad key …"),
    ("digest 0123456789abcdef0123456789abcdef", "digest …"),
    ("mail someone@example.com", "mail …"),
    ("\u{1B}[31mError:\u{1B}[0m lodash@4.17.21 is locked", "Error: lodash@4.17.21 is locked"),
    ("unauthorized: authentication required", "unauthorized: authentication required"),
  ])
  func cleansWhatItKeeps(line: String, expected: String) {
    let home = URL(filePath: "/Users/sample", directoryHint: .isDirectory)

    #expect(ErrorTail.clean([line], home: home) == expected)
  }

  @Test func keepsNothingOfAPrivateKey() {
    let lines = ["-----BEGIN OPENSSH PRIVATE KEY-----", "b3BlbnNzaA", "-----END OPENSSH PRIVATE KEY-----"]

    #expect(ErrorTail.clean(lines, home: URL(filePath: "/Users/sample")) == "")
  }

  /// A command that was cut short is not followed by any other way of removing.
  @Test func neverDeletesTheFolderWhenTheCommandIsStopped() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.cleanUp() }
    try sandbox.file(".npm/_cacache/a")
    var cleaner = sandbox.cleaner()
    cleaner.commands = CommandRunner { command, _ throws(CleanRefusal) in throw .commandStopped(command.name) }

    let outcome = await cleaner.clean(
      CleanItem(folder: sandbox.folder(".npm/_cacache"), method: .officialCommand, offeredAs: .canSweep)
    )

    #expect(outcome.refusal == .commandStopped("npm"))
    #expect(sandbox.exists(".npm/_cacache/a"))
    #expect(try sandbox.history.records().map(\.result) == [.notCleaned])
  }
}
