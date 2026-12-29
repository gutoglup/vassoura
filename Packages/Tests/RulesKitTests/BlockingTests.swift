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
    // A git that answers only after the test lets it, or gives up on its own.
    let script = root.appending(path: "git")
    let release = root.appending(path: "release")
    try Data("""
      #!/bin/sh
      tries=0
      while [ ! -e "\(release.path(percentEncoded: false))" ] && [ $tries -lt 100 ]; do
        sleep 0.1
        tries=$((tries + 1))
      done
      exit 1
      """.utf8).write(to: script)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o755], ofItemAtPath: script.path(percentEncoded: false)
    )
    let client = NodeProjectClient.live(git: Git(executable: script))
    let clock = ContinuousClock()
    let started = clock.now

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

    // Had no thread been free, each git would have waited ten seconds.
    #expect(clock.now - started < .seconds(8))
  }
}
