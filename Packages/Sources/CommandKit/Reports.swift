import CleanKit
import Dependencies
import Foundation
import RulesKit
import ScanKit

/// What the rules say about one folder, and what it takes up when it was scanned.
public struct FolderReport: Codable, Equatable, Sendable {
  public var path: String
  public var bytes: Int64?
  /// `can_sweep`, `review` or `protected`.
  public var status: String
  public var owner: String?
  public var explanation: String
  public var command: String?
  /// The running app or job that keeps the folder from being cleaned.
  public var blockedBy: String?

  init(_ folder: URL, bytes: Int64? = nil, verdict: FolderVerdict, blockedBy: String? = nil) {
    path = folder.path(percentEncoded: false)
    self.bytes = bytes
    status = switch verdict.status {
    case .canSweep: "can_sweep"
    case .review: "review"
    case .protected: "protected"
    }
    owner = verdict.owner
    explanation = verdict.explanation
    command = verdict.command
    self.blockedBy = blockedBy
  }
}

public struct ScanReport: Codable, Equatable, Sendable {
  public var root: String
  public var totalBytes: Int64
  /// More than zero means the sizes are incomplete.
  public var unreadableFolders: Int
  /// Folders a rule knows, largest first. Protected ones are left out.
  public var recognized: [FolderReport]
  /// What is directly inside the root, largest first.
  public var largest: [FolderReport]
}

/// Reading only: nothing here can remove anything.
enum Inspector {
  struct Unfinished: Error {}

  static func scan(_ root: URL) async throws -> ScanResult {
    @Dependency(\.scanClient) var scanner
    for try await event in scanner.scan(ScanRequest(root: root)) {
      if case let .finished(result) = event { return result }
    }
    throw Unfinished()
  }

  static func report(_ root: URL, limit: Int) async throws -> ScanReport {
    @Dependency(\.rules) var rules
    @Dependency(\.keptFolders) var keptFolders
    let result = try await scan(root)
    // The folders the person keeps leave the report, as they leave Sweep. An unreadable list leaves them in.
    let kept = (try? keptFolders.load()) ?? []
    let folders = Dictionary(uniqueKeysWithValues: result.folders.map { ($0.id, $0) })
    let top = (result.rootNode?.childIDs ?? []).compactMap { folders[$0] }
      .filter { KeptFolders.overlaps(result.url(of: $0.id), kept) == nil }

    var recognized: [FolderReport] = []
    var pending = top
    while let folder = pending.popLast() {
      let url = result.url(of: folder.id)
      if KeptFolders.overlaps(url, kept) != nil { continue }
      let verdict = rules.verdict(url)
      if verdict.status == .protected { continue }
      if verdict.ruleID != nil {
        recognized.append(FolderReport(url, bytes: folder.totalBytes, verdict: verdict))
      } else {
        pending += folder.childIDs.compactMap { folders[$0] }
      }
    }

    return ScanReport(
      root: root.path(percentEncoded: false),
      totalBytes: result.totalBytes,
      unreadableFolders: result.unreadable.count,
      recognized: Array(recognized.sorted { ($0.bytes ?? 0, $1.path) > ($1.bytes ?? 0, $0.path) }.prefix(limit)),
      largest: top.sorted { $0.totalBytes > $1.totalBytes }.prefix(limit).map {
        let url = result.url(of: $0.id)
        return FolderReport(url, bytes: $0.totalBytes, verdict: rules.verdict(url))
      }
    )
  }

  static func explain(_ folder: URL) async -> FolderReport {
    @Dependency(\.rules) var rules
    @Dependency(\.cleaner) var cleaner
    return FolderReport(folder, verdict: rules.verdict(folder), blockedBy: cleaner.appCheck()(folder))
  }
}
