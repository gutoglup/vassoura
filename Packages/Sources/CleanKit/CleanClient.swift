import Dependencies
import DependenciesMacros
import FolderAccessKit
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
  /// Ends the official command that `clean` is running now, if any. Its folder
  /// may be left partly cleaned. Moving to the Trash and deleting are not cut short.
  public var stopCommand: @Sendable () -> Void = {}
  /// Starts one check of what is running, then tells for each folder the app or
  /// job that keeps it from being cleaned, if any. The processes are listed once,
  /// so start a new check to see what changed. `clean` checks again by itself.
  public var appCheck: @Sendable () -> @Sendable (_ folder: URL) -> String? = { { _ in nil } }
  /// Whether the app can run an official command: its tool is installed where it
  /// is looked for, and the app is not sandboxed.
  public var canRun: @Sendable (_ command: OfficialCommand) -> Bool = { _ in false }
  /// Whether the tool is installed, even if the app may not run it.
  public var isInstalled: @Sendable (_ command: OfficialCommand) -> Bool = { _ in false }
  /// Whether a CI runner job is in progress. Counts as yes when in doubt.
  public var runnerJob: @Sendable () -> Bool = { true }
  /// Why a folder picked by hand can't be moved to the Trash, as far as its path
  /// tells: quick enough to ask on every selection. `review` looks inside too.
  public var refusalToTrash: @Sendable (_ folder: URL, _ scanRoot: URL) async -> CleanRefusal? = { _, _ in
    .protected
  }
  /// Looks over a folder picked by hand, inside and out, for the person to confirm.
  public var review:
    @Sendable (_ folder: URL, _ scanRoot: URL, _ offeredAs: FolderVerdict.Status) async
      -> Result<FolderReview, CleanRefusal> = { _, _, _ in .failure(.protected) }
  /// Moves a confirmed folder to the Trash, after checking all of it again. It
  /// never deletes.
  public var trash: @Sendable (_ review: FolderReview) async -> CleanOutcome = { review in
    CleanOutcome(item: review.item, refusal: .protected)
  }

  /// Looks over a large file picked by hand, for the person to confirm.
  public var reviewFile:
    @Sendable (_ file: URL, _ scanRoot: URL) async -> Result<FileReview, CleanRefusal> = { _, _ in
      .failure(.protected)
    }
  /// Moves a confirmed file to the Trash, after checking it again. It never deletes.
  public var trashFile: @Sendable (_ review: FileReview) async -> CleanOutcome = { review in
    CleanOutcome(item: review.item, refusal: .protected)
  }
  /// Moves an item the app took to the Trash back to where it was. Never overwrites.
  public var putBack: @Sendable (CleanRecord) async -> Result<Void, PutBackRefusal> = { _ in .failure(.notRecorded) }
  /// Newest first.
  public var history: @Sendable () async throws -> [CleanRecord]
}

extension CleanClient: DependencyKey {
  public static var liveValue: Self {
    @Dependency(\.rules) var rules
    @Dependency(\.nodeProjects) var nodeProjects
    @Dependency(\.buildFolders) var buildFolders
    @Dependency(\.folderAccess) var folderAccess
    let home = HomeFolder.real
    let history = CleanHistory(file: CleanHistory.defaultFile)
    let kept = KeptFolders(file: KeptFolders.defaultFile)
    let cleaner = Cleaner(
      protection: Protection(home: home, userDataFolders: UserData.folders(home: home)),
      history: history,
      apps: .live,
      commands: .live(home: home),
      verdict: { [rules] in rules.verdict($0) },
      project: { [nodeProjects] in await nodeProjects.inspect($0) },
      builds: buildFolders,
      moveToTrash: {
        var inTrash: NSURL?
        try FileManager.default.trashItem(at: $0, resultingItemURL: &inTrash)
        return inTrash as URL?
      },
      delete: { try FileManager.default.removeItem(at: $0) },
      now: { Date() },
      isRoot: { geteuid() == 0 },
      granted: { [folderAccess] in folderAccess.isSandboxed() ? folderAccess.open() : nil },
      kept: { try kept.load() }
    )
    let commandStop = CommandStop()
    return Self(
      clean: { Self.stream($0, with: cleaner, commandStop) },
      stopCommand: { commandStop.stop() },
      appCheck: { [rules, buildFolders] in
        let apps = RunningApps.live(processes: ProcessList.live.snapshot())
        return { folder in
          apps.owner(rules.verdict(folder).ruleID ?? buildFolders.recognize(folder)?.ruleID ?? "")
        }
      },
      canRun: { !CommandRunner.isSandboxed && CommandRunner.executable(for: $0) != nil },
      isInstalled: { CommandRunner.isInstalled($0) },
      runnerJob: { RunningApps.live.owner("runner.work") != nil },
      refusalToTrash: { cleaner.refusalToTrash($0, scanRoot: $1) },
      review: { folder, scanRoot, offeredAs in
        do throws(CleanRefusal) {
          return .success(try await cleaner.review(folder, scanRoot: scanRoot, offeredAs: offeredAs))
        } catch {
          return .failure(error)
        }
      },
      trash: { await cleaner.trash($0) },
      reviewFile: { file, scanRoot in
        do throws(CleanRefusal) {
          return .success(try cleaner.reviewFile(file, scanRoot: scanRoot))
        } catch {
          return .failure(error)
        }
      },
      trashFile: { await cleaner.trashFile($0) },
      putBack: { record in
        let result = PutBack().perform(record)
        if case .success = result {
          // Its own line, so the history says it was put back.
          try? history.append(
            CleanRecord(
              date: Date(), path: record.path, result: .putBack, freedBytes: 0,
              trashedBytes: 0, note: nil, trashed: nil))
        }
        return result
      },
      history: { try history.records() }
    )
  }

  public static let testValue = Self()

  static func stream(
    _ items: [CleanItem], with cleaner: Cleaner, _ commandStop: CommandStop
  ) -> AsyncStream<CleanOutcome> {
    var cleaner = cleaner
    // Watched from now, so a Stop before the command starts counts too.
    cleaner.isStopRequested = commandStop.watch()
    return AsyncStream { [cleaner] continuation in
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
