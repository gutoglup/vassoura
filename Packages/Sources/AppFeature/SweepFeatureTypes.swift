import CleanKit
import Foundation
import RulesKit
import ScanKit

/// The values a sweep works with: suggestions, the plan for each, and the run that cleans them.
extension SweepFeature {
  /// One folder that is suggested.
  public struct Item: Equatable, Identifiable, Sendable {
    public var path: Path
    public var url: URL
    public var sizeInBytes: Int64
    public var verdict: FolderVerdict
    public var project: NodeProject?
    public var buildProject: BuildProject?

    public var id: Path { path }
    /// Set when the app can't run the command: the tool is missing, or the app is sandboxed.
    public var isCommandMissing = false
    /// The command for the person to run, when the app can't and the tool is installed.
    public var commandToCopy: String?

    /// The official command, only when it can really be run.
    public var command: OfficialCommand? { isCommandMissing ? nil : OfficialCommand.forRule(verdict.ruleID) }

    /// The person's data is only ever cleaned by the tool that owns it.
    public var methods: [CleanMethod] {
      if verdict.isUserData { return [.officialCommand] }
      return command == nil ? [.trash, .deletePermanently] : [.officialCommand, .trash, .deletePermanently]
    }

    /// The package caches and the folders that say little alone get a longer name.
    public var name: String {
      if let buildProject { return buildProject.name }
      if SweepFeature.packageCaches.contains(verdict.ruleID ?? "") { return verdict.owner ?? path.last ?? "" }
      let needsParent = ["node_modules", "_work", "_diag"].contains(path.last ?? "")
      return path.suffix(needsParent ? 2 : 1).joined(separator: "/")
    }
  }

  public struct Group: Equatable, Identifiable, Sendable {
    public var title: String
    public var subtitle: String
    public var items: [Item]

    public var id: String { "\(title)/\(subtitle)" }
    public var sizeInBytes: Int64 { items.reduce(0) { $0 + $1.sizeInBytes } }
  }

  /// An item and how it is to be removed, fixed at the moment of the review.
  public struct Planned: Equatable, Identifiable, Sendable {
    public var item: Item
    public var method: CleanMethod

    public var id: Path { item.path }
    var cleanItem: CleanItem {
      CleanItem(folder: item.url, method: method, offeredAs: item.verdict.status)
    }
  }

  public struct Report: Equatable, Identifiable, Sendable {
    public var planned: Planned
    public var outcome: CleanOutcome

    public var id: Path { planned.id }
  }

  public struct Run: Equatable, Sendable {
    /// What this run cleans, in order.
    public var batch: [Planned]
    public var done = 0
    /// Everything attempted so far, including runs before a "Try Again".
    public var reports: [Report] = []
    public var isStopping = false
    /// When the current item started, to show for how long it has been at work.
    public var currentStarted = Date.distantPast
    /// Set once Undo has run. `undoNotes` says why each item could not go back.
    public var undone = false
    public var undoNotes: [String] = []
    /// The free space before the run, when it was known. Nil for a retry, which
    /// is not explained.
    public var freeBefore: Int64?
    /// What the result says about the free space after the run.
    public var spaceGap = CleanupSpaceGap.none

    public var current: Planned? { done < batch.count ? batch[done] : nil }
    public var cleaned: [Report] { reports.filter { $0.outcome.refusal == nil } }
    public var failed: [Report] { reports.filter { $0.outcome.refusal != nil } }
    /// Left alone because the person pressed Stop.
    public var notStarted: Int { batch.count - done }
    public var freedBytes: Int64 { reports.reduce(0) { $0 + $1.outcome.freedBytes } }
    public var trashedBytes: Int64 { reports.reduce(0) { $0 + $1.outcome.trashedBytes } }
  }

  public enum Phase: Equatable, Sendable {
    case list
    case simulation
    case cleaning(Run)
    case result(Run)
  }
}
