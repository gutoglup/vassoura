import BlockingKit
import Dependencies
import DependenciesMacros
import Foundation

/// Looks at the project behind a `node_modules` folder.
@DependencyClient
public struct NodeProjectClient: Sendable {
  /// `nil` if the folder doesn't belong to a Node project.
  public var inspect: @Sendable (_ nodeModules: URL) async -> NodeProject?
}

extension NodeProjectClient: DependencyKey {
  public static var liveValue: Self { live(git: Git.installed()) }

  static func live(git: Git?) -> Self {
    let inspector = NodeProjectInspector(git: git)
    // Waiting for git and walking the project both block their thread.
    return Self(inspect: { folder in
      await withTaskExecutorPreference(BlockingExecutor.shared) { inspector.inspect(nodeModules: folder) }
    })
  }

  public static let previewValue = Self(inspect: { _ in nil })
  public static let testValue = Self()
}

extension DependencyValues {
  public var nodeProjects: NodeProjectClient {
    get { self[NodeProjectClient.self] }
    set { self[NodeProjectClient.self] = newValue }
  }
}
