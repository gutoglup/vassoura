import Foundation
@testable import RulesKit
import Testing

struct BlockingTests {
  /// As many inspections as there are cores, each waiting for a slow git: on
  /// Swift's own threads nothing else could run until one of them ended.
  @Test func waitingForGitLeavesOtherTasksRunning() async throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: "vassoura-blocking-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let modules = root.appending(path: "node_modules", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: modules, withIntermediateDirectories: true)
    try Data("{}".utf8).write(to: root.appending(path: "package.json"))
    // A git that answers only after the test lets it. It gives up on its own, and
    // leaves a note: what counts is the order of the two, not how long a slow Mac takes.
    let script = root.appending(path: "git")
    let release = root.appending(path: "release")
    let gaveUp = root.appending(path: "gave-up")
    try Data("""
      #!/bin/sh
      tries=0
      while [ ! -e "\(release.path(percentEncoded: false))" ] && [ $tries -lt 300 ]; do
        sleep 0.1
        tries=$((tries + 1))
      done
      [ -e "\(release.path(percentEncoded: false))" ] || touch "\(gaveUp.path(percentEncoded: false))"
      exit 1
      """.utf8).write(to: script)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o755], ofItemAtPath: script.path(percentEncoded: false)
    )
    let client = NodeProjectClient.live(git: Git(executable: script, timeout: 120))

    await withTaskGroup(of: Void.self) { group in
      for _ in 0..<ProcessInfo.processInfo.activeProcessorCount {
        group.addTask { _ = await client.inspect(modules) }
      }
      try? await Task.sleep(for: .milliseconds(200))
      // Runs only if a thread is free while every git is still waiting.
      await Task {
        _ = FileManager.default.createFile(atPath: release.path(percentEncoded: false), contents: nil)
      }.value
    }

    // Had no thread been free, a git would have given up before the release.
    #expect(!FileManager.default.fileExists(atPath: gaveUp.path(percentEncoded: false)))
  }
}
