import Dependencies
import DependenciesMacros
import Foundation
import RulesKit

/// The only way to remove anything. Call it with what the person reviewed.
@DependencyClient
public struct CleanClient: Sendable {
  /// One outcome per item, as each finishes. Cancelling lets the current item
  /// finish and starts no other.
  public var clean: @Sendable (_ items: [CleanItem]) -> AsyncStream<CleanOutcome> = { _ in
    AsyncStream { $0.finish() }
  }
  /// The running app or job that keeps this folder from being cleaned, if any.
  public var blockingApp: @Sendable (_ folder: URL) async -> String? = { _ in nil }
  /// Whether the app can run an official command: its tool is installed where it
  /// is looked for, and the app is not sandboxed.
  public var canRun: @Sendable (_ command: OfficialCommand) -> Bool = { _ in false }
  /// Whether the tool is installed, even if the app may not run it.
  public var isInstalled: @Sendable (_ command: OfficialCommand) -> Bool = { _ in false }
  /// Whether a CI runner job is in progress. Counts as yes when in doubt.
  public var runnerJob: @Sendable () -> Bool = { true }
  /// Newest first.
  public var history: @Sendable () async throws -> [CleanRecord]
}

extension CleanClient: DependencyKey {
  public static var liveValue: Self {
    @Dependency(\.rules) var rules
    @Dependency(\.nodeProjects) var nodeProjects
    @Dependency(\.buildFolders) var buildFolders
    let home = HomeFolder.real
    let history = CleanHistory(file: CleanHistory.defaultFile)
    let cleaner = Cleaner(
      protection: Protection(home: home, userDataFolders: UserData.folders(home: home)),
      history: history,
      apps: .live,
      commands: .live(home: home),
      verdict: { [rules] in rules.verdict($0) },
      project: { [nodeProjects] in await nodeProjects.inspect($0) },
      builds: buildFolders,
      moveToTrash: { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) },
      delete: { try FileManager.default.removeItem(at: $0) },
      now: { Date() },
      isRoot: { geteuid() == 0 }
    )
    return Self(
      clean: { Self.stream($0, with: cleaner) },
      blockingApp: { [rules, buildFolders] folder in
        RunningApps.live.owner(rules.verdict(folder).ruleID ?? buildFolders.recognize(folder)?.ruleID ?? "")
      },
      canRun: { !CommandRunner.isSandboxed && CommandRunner.executable(for: $0) != nil },
      isInstalled: { CommandRunner.isInstalled($0) },
      runnerJob: { RunningApps.live.owner("runner.work") != nil },
      history: { try history.records() }
    )
  }

  public static let testValue = Self()

  static func stream(_ items: [CleanItem], with cleaner: Cleaner) -> AsyncStream<CleanOutcome> {
    AsyncStream { continuation in
      let task = Task.detached(priority: .userInitiated) {
        for item in items {
          if Task.isCancelled { break }
          continuation.yield(await cleaner.clean(item))
        }
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }
}

extension DependencyValues {
  public var cleaner: CleanClient {
    get { self[CleanClient.self] }
    set { self[CleanClient.self] = newValue }
  }
}
