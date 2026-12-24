import CleanKit
import Dependencies
import DependenciesMacros
import Foundation
import ScanKit

/// Looks at the runner of this Mac. Besides writing its own two scripts, it
/// changes nothing.
@DependencyClient
public struct RunnerClient: Sendable {
  /// Folders of the runners that are running now.
  public var running: @Sendable () -> [URL] = { [] }
  public var read: @Sendable (_ folder: URL) -> Runner?
  public var isInJob: @Sendable () -> Bool = { false }
  public var usage: @Sendable (_ runner: Runner) async -> RunnerUsage = { _ in RunnerUsage() }
  public var jobs: @Sendable () -> [RunnerJob] = { [] }
  public var hooksAreCreated: @Sendable () -> Bool = { false }
  public var createHooks: @Sendable () throws -> Void
}

extension RunnerClient: DependencyKey {
  public static var liveValue: Self {
    let hooks = JobHooks.standard
    return Self(
      running: {
        let commands = ProcessList.live.entries()?.compactMap(\.command) ?? []
        return Array(Set(commands.compactMap(Runner.folder(ofCommand:)))).sorted { $0.path() < $1.path() }
      },
      read: { Runner.read($0) },
      isInJob: { ProcessList.live.isRunning("Runner\\.Worker") },
      usage: { await usage(of: $0) },
      jobs: { hooks.jobs() },
      hooksAreCreated: { hooks.areCreated },
      createHooks: { try hooks.create() }
    )
  }

  public static let testValue = Self()

  static func usage(of runner: Runner) async -> RunnerUsage {
    let work = await size(runner.workFolder)
    let tools = await size(runner.workFolder.appending(path: "_tool", directoryHint: .isDirectory))
    let logs = await size(runner.folder.appending(path: "_diag", directoryHint: .isDirectory))
    return RunnerUsage(work: max(0, work - tools), tools: tools, logs: logs)
  }

  /// Zero for a folder that isn't there or can't be read.
  private static func size(_ folder: URL) async -> Int64 {
    do {
      for try await event in ScanClient.liveValue.scan(ScanRequest(root: folder)) {
        if case .finished(let result) = event { return result.totalBytes }
      }
    } catch {
      return 0
    }
    return 0
  }
}

extension DependencyValues {
  public var runner: RunnerClient {
    get { self[RunnerClient.self] }
    set { self[RunnerClient.self] = newValue }
  }
}
