import CleanKit
import FolderAccessKit
import Foundation
import LogKit
import RulesKit
import ScanKit

/// One unattended cleanup. It chooses folders and hands them to CleanKit,
/// which checks each one again before acting. Nothing here removes a file.
public struct NightlyRun: Sendable {
  public enum Result: Equatable, Sendable {
    case notDue
    case runnerBusy
    /// The list of kept folders can't be read, so nothing is cleaned tonight.
    case keptUnreadable
    /// The sandboxed app has no folder it may read.
    case noAccess
    case finished([CleanOutcome])
  }

  var store: AutomationStore
  /// Opens the folders the person granted: the sandbox gives this process none
  /// until it does. `false` when there is nothing it may read.
  var openFolders: @Sendable () -> Bool
  var cleaner: CleanClient
  /// Read before anything else: a list that can't be read stops the run.
  var kept = KeptFolders(file: KeptFolders.defaultFile)
  var rules: RulesClient
  var scanIndex: ScanIndexClient
  var record: @Sendable (AutomationRun) throws -> Void
  var size: @Sendable (_ folder: URL) -> Int64
  var now: @Sendable () -> Date
  var calendar: Calendar

  public func run() async throws -> Result {
    var saved = store.load()
    let started = now()
    guard saved.policy.isDue(at: started, lastRun: saved.lastRun, calendar: calendar) else { return .notDue }
    // Not marked as run, so a later start the same night can still do it.
    guard openFolders() else { return .noAccess }
    // Saved first: a run that fails is not tried again the same night.
    saved.lastRun = started
    try store.save(saved)
    guard !cleaner.runnerJob() else {
      // The report is extra: failing to write it changes nothing else.
      keep(AutomationRun(date: started, skippedForRunner: true))
      return .runnerBusy
    }
    // An unreadable list is never taken as an empty one: nothing is cleaned without the person.
    guard let keptList = try? kept.load() else {
      keep(AutomationRun(date: started, skippedForKept: true))
      return .keptUnreadable
    }

    var outcomes: [CleanOutcome] = []
    let found = try await candidates(kept: keptList)
    for category in AutomationPolicy.Category.allCases {
      let limit = saved.policy[category]
      guard limit.isOn else { continue }
      let folders = found.filter { category.ruleIDs.contains($0.ruleID) }
      let bytes = folders.reduce(0) { $0 + size($1.url) }
      guard bytes > Int64(limit.overGB) * 1_000_000_000 else { continue }
      // A job may have started while the earlier folders were cleaned.
      guard !cleaner.runnerJob() else { break }
      let items = folders.map {
        CleanItem(
          folder: $0.url,
          // Without the tool that has the command, the folder goes to the Trash.
          method: OfficialCommand.forRule($0.ruleID).map(cleaner.canRun) == true ? .officialCommand : .trash,
          offeredAs: .canSweep
        )
      }
      for await outcome in cleaner.clean(items) { outcomes.append(outcome) }
    }
    keep(await report(of: outcomes, at: started))
    return .finished(outcomes)
  }

  /// What was removed and what each category holds afterwards. Read only.
  private func report(of outcomes: [CleanOutcome], at date: Date) async -> AutomationRun {
    let removals = outcomes.filter { $0.refusal == nil }.map { outcome in
      let folder = outcome.item.folder
      let verdict = rules.verdict(folder)
      let isCommand = outcome.item.method == .officialCommand
      return AutomationRun.Removal(
        name: isCommand
          ? verdict.owner ?? folder.lastPathComponent
          : folder.pathComponents.suffix(2).joined(separator: "/"),
        command: isCommand ? verdict.ruleID.flatMap(OfficialCommand.forRule)?.line : nil,
        freedBytes: outcome.freedBytes, trashedBytes: outcome.trashedBytes,
        path: folder.path(percentEncoded: false), trashed: outcome.trashed
      )
    }
    var left: [Candidate] = []
    do {
      left = try await candidates(kept: kept.load())
    } catch {
      ModuleLog.automation.failure("What is left to sweep couldn't be read", error)
    }
    var used: [String: Int64] = [:]
    for category in AutomationPolicy.Category.allCases {
      used[category.rawValue] = left.filter { category.ruleIDs.contains($0.ruleID) }.reduce(0) { $0 + size($1.url) }
    }
    var simulators: [Candidate] = []
    do {
      let keptNow = try kept.load()
      simulators = try await folders { $0.hasPrefix("simulators.") }
        .filter { KeptFolders.overlaps($0.url, keptNow) == nil }
    } catch {
      ModuleLog.automation.failure("The simulators couldn't be read", error)
    }
    return AutomationRun(
      date: date, removals: removals, used: used,
      simulatorBytes: simulators.reduce(0) { $0 + size($1.url) }
    )
  }

  private func keep(_ run: AutomationRun) {
    do {
      try record(run)
    } catch {
      ModuleLog.automation.failure("The report of a scheduled run couldn't be saved", error)
    }
  }

  private struct Candidate {
    let url: URL
    let ruleID: String
  }

  /// The folders of the last scan that one of the categories covers, without the kept ones.
  private func candidates(kept keptList: [URL]) async throws -> [Candidate] {
    let allowed = AutomationPolicy.Category.allCases.reduce(into: Set<String>()) { $0.formUnion($1.ruleIDs) }
    let found = try await folders(onlySweepable: true) { allowed.contains($0) }
    return found.filter { KeptFolders.overlaps($0.url, keptList) == nil }
  }

  private func folders(
    onlySweepable: Bool = false, where isWanted: @escaping @Sendable (_ ruleID: String) -> Bool
  ) async throws -> [Candidate] {
    guard let root = try await scanIndex.load()?.root else { return [] }
    let url = { @Sendable (path: [String]) in
      path.reduce(root) { $0.appending(path: $1, directoryHint: .isDirectory) }
    }
    let found = try await scanIndex.find { [rules] path in
      let verdict = rules.verdict(url(path))
      if verdict.status == .protected { return .skip }
      if let id = verdict.ruleID, isWanted(id), !onlySweepable || verdict.status == .canSweep { return .take }
      return .descend
    }
    return found.compactMap { folder in
      let location = url(folder.path)
      return rules.verdict(location).ruleID.map { Candidate(url: location, ruleID: $0) }
    }
  }
}

extension NightlyRun {
  /// For the process the launch agent starts.
  public static func live() -> Self {
    Self(
      store: .live,
      openFolders: {
        let access = FolderAccessClient.liveValue
        return !access.isSandboxed() || !access.open().isEmpty
      },
      cleaner: CleanClient.liveValue,
      rules: RulesClient.liveValue,
      scanIndex: ScanIndexClient.liveValue,
      record: { try RunLog.live.append($0) },
      size: { allocatedBytes(in: $0) },
      now: { Date() },
      calendar: .current
    )
  }

  /// Read only. Links are not followed.
  static func allocatedBytes(in folder: URL) -> Int64 {
    let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
    let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys))
    var total: Int64 = 0
    while let url = files?.nextObject() as? URL {
      let values = try? url.resourceValues(forKeys: keys)
      if values?.isRegularFile == true { total += Int64(values?.totalFileAllocatedSize ?? 0) }
    }
    return total
  }
}
