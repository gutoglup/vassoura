import Dependencies
import DependenciesMacros
import Foundation

/// Remembers the last scan, so the app can show it as soon as it opens.
@DependencyClient
public struct ScanIndexClient: Sendable {
  /// The stored scan, or `nil` if there is none yet.
  public var load: @Sendable () async throws -> IndexedScan?
  /// The folders inside the one reached by `path` from the scan root.
  public var children: @Sendable (_ path: [String]) async throws -> [IndexedFolder]
  public var save: @Sendable (_ result: ScanResult, _ finishedAt: Date) async throws -> Void
}

extension ScanIndexClient: DependencyKey {
  public static var liveValue: Self {
    let index = ScanIndex(file: ScanIndex.defaultFile)
    return Self(
      load: { try await index.load() },
      children: { try await index.children(of: $0) },
      save: { try await index.save($0, finishedAt: $1) }
    )
  }

  public static let previewValue = Self(load: { nil }, children: { _ in [] }, save: { _, _ in })

  public static let testValue = Self()
}

extension DependencyValues {
  public var scanIndex: ScanIndexClient {
    get { self[ScanIndexClient.self] }
    set { self[ScanIndexClient.self] = newValue }
  }
}
