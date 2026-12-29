import Foundation

/// What a project's folder and its git repository say about the work in it.
/// Both `node_modules` and build folders are judged by this. It only reads.
struct ProjectState: Sendable {
  let git: Git?

  struct Repository {
    let top: URL
    let directory: URL
    let commonDirectory: URL

    /// Files git rewrites when the person works in the repository.
    var activityFiles: [URL] {
      [
        directory.appending(path: "HEAD"),
        directory.appending(path: "logs/HEAD"),
        commonDirectory.appending(path: "FETCH_HEAD"),
      ]
    }
  }

  func repository(of root: URL) -> Repository? {
    guard
      let answer = try? git?.output(
        ["rev-parse", "--path-format=absolute", "--show-toplevel", "--git-dir", "--git-common-dir"], in: root
      )
    else { return nil }
    let paths = answer.split(separator: "\n").map { URL(filePath: String($0), directoryHint: .isDirectory) }
    guard paths.count == 3 else { return nil }
    return Repository(top: paths[0], directory: paths[1], commonDirectory: paths[2])
  }

  /// `tracked` is what git must know about, inside `root`, for the repository
  /// to be this project's.
  func changes(in root: URL, repository: Repository?, tracked: String) -> NodeProject.Changes {
    guard let git else { return .unknown }
    guard let repository else {
      // Git failing inside a repository is not the same as having none.
      return hasGitFolder(atOrAbove: root) ? .unknown : .notTracked
    }
    // A home folder kept in git can ignore the project: that is not tracking it.
    guard (try? git.output(["ls-files", "--error-unmatch", tracked], in: root)) != nil else {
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

  /// Newest change to a file of the project, skipping git's own files and the
  /// folders `isGenerated` names. `nil` if any folder can't be read.
  func newestSource(in root: URL, isGenerated: (URL) -> Bool) -> Date? {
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
        if url.lastPathComponent == ".git" || isGenerated(url) { files?.skipDescendants() }
      } else if url.lastPathComponent != ".DS_Store", let date = values?.contentModificationDate {
        newest = max(newest ?? date, date)
      }
    }
    return complete ? newest : nil
  }

  func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
  }

  func modified(_ url: URL) -> Date? {
    let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
    return attributes?[.modificationDate] as? Date
  }

  private func hasGitFolder(atOrAbove folder: URL) -> Bool {
    var folder = folder.standardizedFileURL
    while folder.pathComponents.count > 1 {
      if exists(folder.appending(path: ".git")) { return true }
      folder.deleteLastPathComponent()
    }
    return false
  }
}
