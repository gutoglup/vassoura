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
  public static var liveValue: Self {
    let inspector = NodeProjectInspector(git: Git.installed())
    return Self(inspect: { inspector.inspect(nodeModules: $0) })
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
