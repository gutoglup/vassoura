import CleanKit
import Foundation
import RulesKit
import ScanKit

/// One item of a past cleanup, as the screen and the report show it.
public struct CleanedItem: Equatable, Sendable {
  public var date: Date
  public var name: String
  /// The path, the command that ran, or why nothing was cleaned.
  public var detail: String
  public var result: CleanRecord.Result
  public var freedBytes: Int64
  public var trashedBytes: Int64
  /// The record to put back, when the app moved it to the Trash and it has not
  /// been put back since.
  public var putBack: CleanRecord?

  public var bytes: Int64 { freedBytes + trashedBytes }

  init(_ record: CleanRecord, verdict: FolderVerdict, home: URL, putBackDone: Bool = false) {
    let folder = URL(filePath: record.path, directoryHint: .isDirectory)
    date = record.date
    putBack = record.result == .movedToTrash && record.trashed != nil && !putBackDone ? record : nil
    result = record.result
    freedBytes = record.freedBytes
    trashedBytes = record.trashedBytes
    let last = folder.lastPathComponent
    name = last == "node_modules" ? "\(folder.deletingLastPathComponent().lastPathComponent)/\(last)" : last
    switch record.result {
    case .officialCommand:
      name = verdict.owner ?? name
      detail = OfficialCommand.forRule(verdict.ruleID)?.line ?? HomePath.short(record.path, home: home)
    case .notCleaned:
      detail = HomePath.scrub(record.note ?? "", home: home)
    case .movedToTrash, .deletedPermanently, .putBack:
      detail = HomePath.short(record.path, home: home)
    }
  }
}

/// Writes paths without the person's user name.
enum HomePath {
  static func short(_ path: String, home: URL) -> String {
    var root = home.path(percentEncoded: false)
    while root.count > 1, root.hasSuffix("/") { root.removeLast() }
    var path = path
    while path.count > 1, path.hasSuffix("/") { path.removeLast() }
    if path == root { return "~" }
    return path.hasPrefix(root + "/") ? "~" + path.dropFirst(root.count) : scrub(path, home: home)
  }

  /// For free text, such as an error message that quotes a path.
  static func scrub(_ text: String, home: URL) -> String {
    let user = home.lastPathComponent
    var root = home.path(percentEncoded: false)
    while root.count > 1, root.hasSuffix("/") { root.removeLast() }
    let text = text.replacingOccurrences(of: root, with: "~")
    return user.count > 1 ? text.replacingOccurrences(of: "/Users/\(user)", with: "~") : text
  }
}

/// A line of the timeline.
public struct HistoryEntry: Equatable, Identifiable, Sendable {
  public enum Kind: Equatable, Sendable {
    case cleanup([CleanedItem])
    /// `previous` is the scan of the same folder made before this one.
    case scan(ScanSnapshot, previous: ScanSnapshot?)
  }

  public let id: String
  public let date: Date
  public let kind: Kind

  /// Items cleaned closer together than this are one cleanup.
  static let cleanupGap: TimeInterval = 5 * 60

  /// Newest first.
  static func timeline(items: [CleanedItem], scans: [ScanSnapshot]) -> [HistoryEntry] {
    var batches: [[CleanedItem]] = []
    for item in items.sorted(by: { $0.date < $1.date }) {
      if let last = batches.last?.last, item.date.timeIntervalSince(last.date) <= cleanupGap {
        batches[batches.count - 1].append(item)
      } else {
        batches.append([item])
      }
    }
    var entries = batches.compactMap { batch in
      batch.first.map {
        HistoryEntry(id: "cleanup-\($0.date.timeIntervalSinceReferenceDate)", date: $0.date, kind: .cleanup(batch))
      }
    }
    for scan in scans {
      entries.append(
        HistoryEntry(
          id: "scan-\(scan.id)", date: scan.finishedAt,
          kind: .scan(scan, previous: scans.previous(to: scan))
        )
      )
    }
    return entries.sorted { $0.date > $1.date }
  }
}

extension [ScanSnapshot] {
  /// The newest scan of the same folder made before `scan`.
  func previous(to scan: ScanSnapshot) -> ScanSnapshot? {
    filter { $0.root == scan.root && $0.finishedAt < scan.finishedAt }
      .max { $0.finishedAt < $1.finishedAt }
  }
}
