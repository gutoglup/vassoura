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
    guard exists(root.appending(path: "package.json")) else { return nil }

    let repository = repository(of: root)
    // In a workspace the lockfile sits at the repository root.
    var folder = root.standardizedFileURL
    let top = repository?.top.standardizedFileURL ?? folder
    var lockfile: (url: URL, manager: NodeProject.PackageManager)?
    while lockfile == nil {
      lockfile = Self.lockfiles
        .map { (url: folder.appending(path: $0.name), manager: $0.manager) }
        .first { exists($0.url) }
      guard folder.pathComponents.count > top.pathComponents.count else { break }
      folder.deleteLastPathComponent()
    }

    let changes = changes(in: root, repository: repository)
    let gitFiles = repository.map { repository in
      [
        repository.directory.appending(path: "HEAD"),
        repository.directory.appending(path: "logs/HEAD"),
        repository.commonDirectory.appending(path: "FETCH_HEAD"),
      ]
    } ?? []
    let others = (gitFiles + [lockfile?.url].compactMap { $0 }).compactMap(modified)
    let lastActive = newestSource(in: root).map { sources in
      (others + [sources]).max() ?? sources
    }
    return NodeProject(packageManager: lockfile?.manager, lastActive: lastActive, changes: changes)
  }

  private struct Repository {
    let top: URL
    let directory: URL
    let commonDirectory: URL
  }

  private func repository(of root: URL) -> Repository? {
    guard
      let answer = try? git?.output(
        ["rev-parse", "--path-format=absolute", "--show-toplevel", "--git-dir", "--git-common-dir"], in: root
      )
    else { return nil }
    let paths = answer.split(separator: "\n").map { URL(filePath: String($0), directoryHint: .isDirectory) }
    guard paths.count == 3 else { return nil }
    return Repository(top: paths[0], directory: paths[1], commonDirectory: paths[2])
  }

  private func changes(in root: URL, repository: Repository?) -> NodeProject.Changes {
    guard let git else { return .unknown }
    guard let repository else {
      // Git failing inside a repository is not the same as having none.
      return hasGitFolder(atOrAbove: root) ? .unknown : .notTracked
    }
    // A home folder kept in git can ignore the project: that is not tracking it.
    guard (try? git.output(["ls-files", "--error-unmatch", "package.json"], in: root)) != nil else {
      return .notTracked
    }
    do {
      // Looking inside submodules would run their own configuration.
      let index = try git.output(["ls-files", "--stage"], in: repository.top)
      guard !index.split(separator: "\n").contains(where: { $0.hasPrefix("160000 ") }) else { return .unknown }
      let status = try git.output(
        ["status", "--porcelain", "--untracked-files=normal", "--ignore-submodules=all"],
        in: repository.top,
        overrides: try git.filterOverrides(in: repository.top)
      )
      return status.isEmpty ? .none : .uncommitted
    } catch {
      return .unknown
    }
  }

  /// Newest change to a file of the project, skipping installed packages and
  /// git's own files. `nil` if any folder can't be read.
  private func newestSource(in root: URL) -> Date? {
    let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
    var complete = true
    let files = FileManager.default.enumerator(
      at: root,
      includingPropertiesForKeys: keys,
      errorHandler: { _, _ in
        complete = false
        return true
      }
    )
    var newest: Date?
    while let url = files?.nextObject() as? URL {
      let values = try? url.resourceValues(forKeys: Set(keys))
      if values?.isDirectory == true {
        if ["node_modules", ".git"].contains(url.lastPathComponent) { files?.skipDescendants() }
      } else if url.lastPathComponent != ".DS_Store", let date = values?.contentModificationDate {
        newest = max(newest ?? date, date)
      }
    }
    return complete ? newest : nil
  }

  private func hasGitFolder(atOrAbove folder: URL) -> Bool {
    var folder = folder.standardizedFileURL
    while folder.pathComponents.count > 1 {
      if exists(folder.appending(path: ".git")) { return true }
      folder.deleteLastPathComponent()
    }
    return false
  }

  private func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
  }

  private func modified(_ url: URL) -> Date? {
    let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
    return attributes?[.modificationDate] as? Date
  }
}
