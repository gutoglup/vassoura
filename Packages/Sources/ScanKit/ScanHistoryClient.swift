import Dependencies
import DependenciesMacros
import Foundation

/// Remembers past scans, so that they can be compared.
@DependencyClient
public struct ScanHistoryClient: Sendable {
  /// Newest first.
  public var snapshots: @Sendable () async throws -> [ScanSnapshot]
  /// Folder sizes of one scan, by path from the root joined by "/".
  public var folders: @Sendable (_ id: Int64) async throws -> [String: Int64]
  public var record:
    @Sendable (_ result: ScanResult, _ finishedAt: Date, _ access: ScanAccess) async throws -> Void
  public var setSweepable: @Sendable (_ bytes: Int64, _ finishedAt: Date) async throws -> Void
}

extension ScanHistoryClient: DependencyKey {
  public static var liveValue: Self {
    let history = ScanHistory(file: ScanHistory.defaultFile)
    return Self(
      snapshots: { try await history.snapshots() },
      folders: { try await history.folders(of: $0) },
      record: { try await history.record($0, finishedAt: $1, access: $2) },
      setSweepable: { try await history.setSweepable($0, finishedAt: $1) }
    )
  }

  public static let previewValue = Self(
    snapshots: { [] }, folders: { _ in [:] }, record: { _, _, _ in }, setSweepable: { _, _ in }
  )

  public static let testValue = Self()
}

extension DependencyValues {
  public var scanHistory: ScanHistoryClient {
    get { self[ScanHistoryClient.self] }
    set { self[ScanHistoryClient.self] = newValue }
  }
}
