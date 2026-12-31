import Dependencies
import DependenciesMacros
import Foundation

/// The list of kept folders for the screens. The cleaner reads the list again
/// before any removal, so this client never decides on its own what is cleaned.
@DependencyClient
public struct KeptFoldersClient: Sendable {
  public var load: @Sendable () throws -> [URL] = { [] }
  public var keep: @Sendable (_ folder: URL) throws -> Void
  public var stopKeeping: @Sendable (_ folder: URL) throws -> Void
}

extension KeptFoldersClient: DependencyKey {
  public static var liveValue: Self {
    let kept = KeptFolders(file: KeptFolders.defaultFile)
    return Self(
      load: { try kept.load() },
      keep: { try kept.keep($0) },
      stopKeeping: { try kept.stopKeeping($0) }
    )
  }

  public static let testValue = Self(
    load: { [] },
    keep: { _ in },
    stopKeeping: { _ in }
  )
}

extension DependencyValues {
  public var keptFolders: KeptFoldersClient {
    get { self[KeptFoldersClient.self] }
    set { self[KeptFoldersClient.self] = newValue }
  }
}
