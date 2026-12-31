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
  /// The large files under the folder reached by `path`, largest first.
  public var largeFiles: @Sendable (_ path: [String]) async throws -> [IndexedLargeFile]
  /// Searches the whole stored scan.
  public var find: @Sendable (_ visit: @escaping @Sendable ([String]) -> FolderVisit) async throws -> [FoundFolder]
  public var save: @Sendable (_ result: ScanResult, _ finishedAt: Date, _ cursor: EventCursor?) async throws -> Void
  /// Where to read changes from, or `nil` if only a full scan can refresh.
  public var cursor: @Sendable () async throws -> EventCursor?
  /// Reads again only the folders that changed.
  public var update: @Sendable (_ changes: FileChanges, _ date: Date) async throws -> IndexUpdate
  /// Reads again only the cleaned folders, and the Trash if it got something.
  public var refresh: @Sendable (_ cleaned: [[String]], _ trash: [String]?, _ date: Date) async throws -> IndexUpdate
}

extension ScanIndexClient: DependencyKey {
  public static var liveValue: Self {
    let index = ScanIndex(file: ScanIndex.defaultFile)
    return Self(
      load: { try await index.load() },
      children: { try await index.children(of: $0) },
      largeFiles: { try await index.largeFiles(under: $0) },
      find: { try await index.find($0) },
      save: { try await index.save($0, finishedAt: $1, cursor: $2) },
      cursor: { try await index.cursor() },
      update: { try await index.update($0, at: $1) },
      refresh: { try await index.refresh(cleaned: $0, trash: $1, at: $2) }
    )
  }

  public static let previewValue = Self(
    load: { nil }, children: { _ in [] }, largeFiles: { _ in [] }, find: { _ in [] }, save: { _, _, _ in },
    cursor: { nil }, update: { _, _ in .unchanged }, refresh: { _, _, _ in .unchanged }
  )

  public static let testValue = Self()
}

extension DependencyValues {
  public var scanIndex: ScanIndexClient {
    get { self[ScanIndexClient.self] }
    set { self[ScanIndexClient.self] = newValue }
  }
}
