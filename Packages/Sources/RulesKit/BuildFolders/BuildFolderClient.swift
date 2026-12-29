import Dependencies
import DependenciesMacros
import Foundation

/// Looks for build folders inside projects.
@DependencyClient
public struct BuildFolderClient: Sendable {
  /// What wrote the folder, told by its contents. Quick: ask it of any folder.
  public var recognize: @Sendable (_ folder: URL) -> BuildProject.Tool? = { _ in nil }
  /// `nil` unless the folder is the build output of the project it is in.
  public var inspect: @Sendable (_ folder: URL) async -> BuildProject?
}

extension BuildFolderClient: DependencyKey {
  public static var liveValue: Self {
    let inspector = BuildFolderInspector(git: Git.installed())
    return Self(recognize: { inspector.recognize($0) }, inspect: { inspector.inspect($0) })
  }

  public static let previewValue = Self(recognize: { _ in nil }, inspect: { _ in nil })
  /// Finds nothing, rather than failing: every search asks, and most tests have no build folders.
  public static let testValue = previewValue
}

extension DependencyValues {
  public var buildFolders: BuildFolderClient {
    get { self[BuildFolderClient.self] }
    set { self[BuildFolderClient.self] = newValue }
  }
}
