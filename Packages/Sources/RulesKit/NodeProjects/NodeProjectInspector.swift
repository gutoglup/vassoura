import Foundation

/// Reads a project to learn when it was last worked on and whether it holds
/// uncommitted changes. It only reads.
struct NodeProjectInspector: Sendable {
  let git: Git?

  private static let lockfiles: [(name: String, manager: NodeProject.PackageManager)] = [
    ("pnpm-lock.yaml", .pnpm), ("yarn.lock", .yarn), ("bun.lock", .bun), ("bun.lockb", .bun),
    ("package-lock.json", .npm), ("npm-shrinkwrap.json", .npm),
  ]

  /// `nil` if the folder's parent isn't a Node project.
  func inspect(nodeModules: URL) -> NodeProject? {
    let root = nodeModules.deletingLastPathComponent()
    let state = ProjectState(git: git)
    guard state.exists(root.appending(path: "package.json")) else { return nil }

    let repository = state.repository(of: root)
    // In a workspace the lockfile sits at the repository root.
    var folder = root.standardizedFileURL
    let top = repository?.top.standardizedFileURL ?? folder
    var lockfile: (url: URL, manager: NodeProject.PackageManager)?
    while lockfile == nil {
      lockfile = Self.lockfiles
        .map { (url: folder.appending(path: $0.name), manager: $0.manager) }
        .first { state.exists($0.url) }
      guard folder.pathComponents.count > top.pathComponents.count else { break }
      folder.deleteLastPathComponent()
    }

    let changes = state.changes(in: root, repository: repository, tracked: "package.json")
    let gitFiles = repository?.activityFiles ?? []
    let others = (gitFiles + [lockfile?.url].compactMap { $0 }).compactMap(state.modified)
    let lastActive = state.newestSource(in: root) { $0.lastPathComponent == "node_modules" }.map { sources in
      (others + [sources]).max() ?? sources
    }
    return NodeProject(packageManager: lockfile?.manager, lastActive: lastActive, changes: changes)
  }
}
