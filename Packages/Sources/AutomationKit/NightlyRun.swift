import CleanKit
import Foundation
import RulesKit
import ScanKit

/// One unattended cleanup. It chooses folders and hands them to CleanKit,
/// which checks each one again before acting. Nothing here removes a file.
public struct NightlyRun: Sendable {
  public enum Result: Equatable, Sendable {
    case notDue
    case runnerBusy
    case finished([CleanOutcome])
  }

  var store: AutomationStore
  var cleaner: CleanClient
  var rules: RulesClient
  var scanIndex: ScanIndexClient
  var size: @Sendable (_ folder: URL) -> Int64
  var now: @Sendable () -> Date
  var calendar: Calendar

  public func run() async throws -> Result {
    var saved = store.load()
    let started = now()
    guard saved.policy.isDue(at: started, lastRun: saved.lastRun, calendar: calendar) else { return .notDue }
    // Saved first: a run that fails is not tried again the same night.
    saved.lastRun = started
    try store.save(saved)
    guard !cleaner.runnerJob() else { return .runnerBusy }

    var outcomes: [CleanOutcome] = []
    let found = try await candidates()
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
          method: OfficialCommand.forRule($0.ruleID) == nil ? .trash : .officialCommand,
          offeredAs: .canSweep
        )
      }
      for await outcome in cleaner.clean(items) { outcomes.append(outcome) }
    }
    return .finished(outcomes)
  }

  private struct Candidate {
    let url: URL
    let ruleID: String
  }

  /// The folders of the last scan that one of the categories covers.
  private func candidates() async throws -> [Candidate] {
    guard let root = try await scanIndex.load()?.root else { return [] }
    let allowed = AutomationPolicy.Category.allCases.reduce(into: Set<String>()) { $0.formUnion($1.ruleIDs) }
    let url = { @Sendable (path: [String]) in
      path.reduce(root) { $0.appending(path: $1, directoryHint: .isDirectory) }
    }
    let found = try await scanIndex.find { [rules] path in
      let verdict = rules.verdict(url(path))
      if verdict.status == .protected { return .skip }
      if let id = verdict.ruleID, allowed.contains(id), verdict.status == .canSweep { return .take }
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
      cleaner: CleanClient.liveValue,
      rules: RulesClient.liveValue,
      scanIndex: ScanIndexClient.liveValue,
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
