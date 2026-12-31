import Foundation
import RulesKit
import ScanKit

/// What grew in a folder between its latest scan and the one about a week
/// before. It says what grew and since when, never who caused it.
public struct ScanGrowth: Equatable, Sendable {
  /// At most this many folders are named on the card.
  public static let namedFolders = 3
  /// The cause is named in the low space alert only when the latest scan is this recent.
  public static let recent: TimeInterval = 2 * 86_400

  public let latest: ScanSnapshot
  public let baseline: ScanSnapshot
  public let comparison: ScanComparison

  public var grownBytes: Int64 { comparison.grownBytes }
  /// Largest growth first.
  public var grew: [FolderChange] { comparison.grew }
  public var namedFolders: [FolderChange] { Array(grew.prefix(Self.namedFolders)) }
  /// True when some files share their blocks, so sizes are approximate.
  public var isApproximate: Bool { latest.approximateBytes > 0 }

  public init(latest: ScanSnapshot, baseline: ScanSnapshot, comparison: ScanComparison) {
    self.latest = latest
    self.baseline = baseline
    self.comparison = comparison
  }

  /// The biggest grown folder, when the latest scan is recent enough to name it.
  public func recentCause(now: Date) -> FolderChange? {
    guard now.timeIntervalSince(latest.finishedAt) <= Self.recent else { return nil }
    return grew.first
  }

  /// `nil` when there is no earlier scan to compare with, as on the first scan.
  public static func load(root: URL, history: ScanHistoryClient, rules: RulesClient) async throws -> ScanGrowth? {
    let scans = try await history.snapshots()
    let path = root.path(percentEncoded: false)
    guard let latest = scans.first(where: { $0.root.path(percentEncoded: false) == path }),
      let baseline = ScanBaseline.pick(for: latest, in: scans)
    else { return nil }
    let comparison = try await HistoryFeature.comparison(baseline, latest, history, rules)
    return ScanGrowth(latest: latest, baseline: baseline, comparison: comparison)
  }
}
