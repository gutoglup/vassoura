import BlockingKit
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
  public static var liveValue: Self { live(git: Git.installed()) }

  static func live(git: Git?) -> Self {
    let inspector = BuildFolderInspector(git: git)
    return Self(
      recognize: { inspector.recognize($0) },
      // Waiting for git and walking the project both block their thread.
      inspect: { folder in
        await withTaskExecutorPreference(BlockingExecutor.shared) { inspector.inspect(folder) }
      }
    )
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
