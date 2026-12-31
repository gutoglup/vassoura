import BlockingKit
import Foundation

/// Walks a folder tree with a queue of folders instead of recursion.
///
/// Up to `maxConcurrentReads` folders are read at the same time by a task
/// group, off Swift's own threads because reading blocks. Workers only read; a
/// single coordinating task merges their results,
/// so the totals need no locks. Hard links are counted once, symlinks are
/// never followed, and folders that cannot be read are reported.
struct Scanner: Sendable {
  let request: ScanRequest
  let report: @Sendable (ScanProgress) -> Void

  /// Two folders per trip to the reading threads pay for the trip. Many more
  /// keep every core busy, and other tasks wait longer for one.
  private static let foldersPerTask = 2

  private struct FolderRead: Sendable {
    let folderID: FolderNode.ID
    let url: URL
    let outcome: Result<[RawEntry], DirectoryReader.ReadFailure>
  }

  /// Everything the coordinating task accumulates. Only that task touches it.
  private struct State {
    let root: URL
    var folders: [FolderNode]
    var pending: [FolderNode.ID] = [0]
    var unreadable: [UnreadableFolder] = []
    var progress = ScanProgress()
    var seenLinks: Set<FileKey> = []
    var links: [LinkClaim] = []
    var largeFiles: [LargeFile] = []
    /// Folders that are a package, or lie inside one: nothing below is listed.
    var packageFolders: Set<FolderNode.ID> = []
    let largeFileThreshold: Int64
    let rootDevice: UInt32?
    let crossesVolumes: Bool
    let skipsMediaLibraries: Bool
    let rootPath: [String]
    let rootDepth: Int

    /// Replaces reading the root by reading `only`. A folder inside another of
    /// them is read as part of it.
    mutating func startAt(_ only: [URL]) {
      let rootNames = root.pathComponents
      let paths = only.map(\.standardizedFileURL.pathComponents)
        .filter { $0.count > rootNames.count && $0.starts(with: rootNames) }
        .sorted { $0.count < $1.count }
      pending = []
      var read: [[String]] = []
      for path in paths where !read.contains(where: path.starts(with:)) {
        read.append(path)
        var id = 0
        for name in path.dropFirst(rootNames.count) {
          if let child = folders[id].childIDs.first(where: { folders[$0].name == name }) {
            id = child
          } else {
            let child = folders.count
            folders.append(FolderNode(id: child, parentID: id, name: name))
            folders[id].childIDs.append(child)
            id = child
          }
        }
        pending.append(id)
      }
    }

    mutating func apply(_ read: FolderRead) {
      progress.foldersScanned += 1
      progress.currentFolder = read.url
      switch read.outcome {
      case .failure(let failure):
        let reason = Scanner.reason(for: failure.code)
        unreadable.append(UnreadableFolder(url: read.url, reason: reason, folderID: read.folderID))
      case .success(let entries):
        for entry in entries { merge(entry, into: read.folderID, at: read.url) }
      }
    }

    private mutating func merge(_ entry: RawEntry, into folderID: FolderNode.ID, at folder: URL) {
      switch entry.kind {
      case .directory:
        // Never cross onto another volume unless asked to.
        if !crossesVolumes, let rootDevice, entry.device != rootDevice { return }
        let id = folders.count
        var child = FolderNode(id: id, parentID: folderID, name: entry.name)
        child.fileID = entry.fileID
        child.lastModified = entry.modified
        folders.append(child)
        folders[folderID].childIDs.append(id)
        if isPackageName(entry.name) || packageFolders.contains(folderID) { packageFolders.insert(id) }
        if skipsMediaLibraries, let library = mediaLibrary(entry.name, in: folder) {
          unreadable.append(UnreadableFolder(url: library, reason: .permissionDenied, folderID: id))
        } else {
          pending.append(id)
        }

      case .file, .symlink, .other:
        addFile(entry, to: folderID)
      }
    }

    /// The URL of the folder `name` inside `folder`, if it is a media library.
    private func mediaLibrary(_ name: String, in folder: URL) -> URL? {
      let url = folder.appending(path: name, directoryHint: .isDirectory)
      return isMediaLibrary(rootPath + url.pathComponents.dropFirst(rootDepth)) ? url : nil
    }

    private mutating func addFile(_ entry: RawEntry, to folderID: FolderNode.ID) {
      // A symlink is a small file of its own: its target is never followed.
      var bytes = entry.allocatedBytes
      if entry.kind == .file, entry.linkCount > 1 {
        let key = FileKey(device: entry.device, fileID: entry.fileID)
        if seenLinks.insert(key).inserted {
          links.append(LinkClaim(file: key, folderID: folderID))
        } else {
          bytes = 0 // another name of a file already counted
        }
      }
      progress.filesScanned += 1
      var node = folders[folderID]
      node.fileCount += 1
      if entry.isPurgeable {
        node.purgeableBytes += bytes
      } else {
        node.ownBytes += bytes
        if entry.mayShareBlocks { node.approximateBytes += bytes }
        progress.bytesFound += bytes
      }
      node.lastModified = max(node.lastModified, entry.modified)
      node.lastAccessed = max(node.lastAccessed, entry.accessed)
      folders[folderID] = node
      if entry.kind == .file, !entry.isPurgeable, bytes >= largeFileThreshold, !packageFolders.contains(folderID) {
        largeFiles.append(LargeFile(
          folderID: folderID, name: entry.name, allocatedBytes: bytes,
          lastModified: entry.modified, lastAccessed: entry.accessed
        ))
      }
    }
  }

  /// Reads the tree one folder at a time, without suspending, for the small
  /// trees an update of the index adds. `counted` are files whose bytes some
  /// folder outside the tree already has.
  func walk(counted: Set<FileKey>) throws -> ScanResult {
    let rootURL = request.root.standardizedFileURL
    var state = state(at: rootURL)
    state.seenLinks = counted
    while let id = state.pending.popLast() {
      try Task.checkCancellation()
      let url = state.folders.url(of: id, root: rootURL)
      state.apply(FolderRead(folderID: id, url: url, outcome: DirectoryReader.read(url.path)))
    }
    return result(state, root: rootURL, duration: .zero)
  }

  private func state(at rootURL: URL) -> State {
    var root = FolderNode(id: 0, parentID: nil, name: rootURL.lastPathComponent)
    var info = stat()
    if lstat(rootURL.path, &info) == 0 {
      root.fileID = UInt64(info.st_ino)
      root.lastModified = Self.modified(info)
    }
    var state = State(
      root: rootURL,
      folders: [root],
      largeFileThreshold: request.largeFileThreshold,
      rootDevice: Self.device(of: rootURL.path),
      crossesVolumes: request.crossesVolumes,
      skipsMediaLibraries: request.skipsMediaLibraries,
      rootPath: request.rootPath,
      rootDepth: request.root.pathComponents.count
    )
    if let only = request.onlyFolders { state.startAt(only) }
    return state
  }

  private func result(_ finished: State, root rootURL: URL, duration: Duration) -> ScanResult {
    var state = finished
    Self.rollUp(&state.folders)
    let root = state.folders[0]
    return ScanResult(
      root: rootURL,
      folders: state.folders,
      unreadable: state.unreadable,
      totalBytes: root.totalBytes,
      approximateBytes: root.approximateBytes,
      purgeableBytes: root.purgeableBytes,
      fileCount: state.progress.filesScanned,
      duration: duration,
      links: state.links,
      largeFiles: state.largeFiles
    )
  }

  func run() async throws -> ScanResult {
    let clock = ContinuousClock()
    let started = clock.now
    let rootURL = request.root.standardizedFileURL
    var state = state(at: rootURL)
    var lastReport = clock.now
    var inFlight = 0

    try await withThrowingTaskGroup(of: [FolderRead].self) { group in
      func launchReads() {
        while inFlight < request.maxConcurrentReads, !state.pending.isEmpty {
          let folders = state.pending.suffix(Self.foldersPerTask).map {
            (id: $0, url: state.folders.url(of: $0, root: rootURL))
          }
          state.pending.removeLast(folders.count)
          inFlight += 1
          group.addTask(executorPreference: BlockingExecutor.shared) { Self.read(folders) }
        }
      }
      launchReads()

      while let reads = try await group.next() {
        inFlight -= 1
        try Task.checkCancellation()
        for read in reads { state.apply(read) }
        if clock.now - lastReport > .milliseconds(100) {
          lastReport = clock.now
          report(state.progress)
        }
        launchReads()
      }
    }
    try Task.checkCancellation()

    if let first = state.unreadable.first, first.url == rootURL {
      throw ScanError.rootNotReadable(first)
    }
    return result(state, root: rootURL, duration: clock.now - started)
  }

  /// Stops between folders when cancelled: the scan then throws, so what is
  /// missing is never used.
  private static func read(_ folders: [(id: FolderNode.ID, url: URL)]) -> [FolderRead] {
    var reads: [FolderRead] = []
    for folder in folders where !Task.isCancelled {
      let outcome = DirectoryReader.read(folder.url.path)
      reads.append(FolderRead(folderID: folder.id, url: folder.url, outcome: outcome))
    }
    return reads
  }

  /// Folders are appended after their parent, so walking backwards sees every
  /// child before its parent.
  private static func rollUp(_ folders: inout [FolderNode]) {
    for index in folders.indices {
      let node = folders[index]
      folders[index].own = OwnValues(
        approximateBytes: node.approximateBytes, purgeableBytes: node.purgeableBytes,
        lastModified: node.lastModified, lastAccessed: node.lastAccessed
      )
    }
    for index in folders.indices.reversed() {
      folders[index].totalBytes += folders[index].ownBytes
      guard let parent = folders[index].parentID else { continue }
      let node = folders[index]
      folders[parent].totalBytes += node.totalBytes
      folders[parent].approximateBytes += node.approximateBytes
      folders[parent].purgeableBytes += node.purgeableBytes
      folders[parent].lastModified = max(folders[parent].lastModified, node.lastModified)
      folders[parent].lastAccessed = max(folders[parent].lastAccessed, node.lastAccessed)
    }
  }

  fileprivate static func reason(for code: Int32) -> UnreadableFolder.Reason {
    code == EACCES || code == EPERM ? .permissionDenied : .other(errno: code)
  }

  static func modified(_ info: stat) -> Date {
    let time = info.st_mtimespec
    return Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1e9)
  }

  static func device(of path: String) -> UInt32? {
    var info = stat()
    guard lstat(path, &info) == 0 else { return nil }
    return UInt32(truncatingIfNeeded: info.st_dev)
  }
}

private func max(_ lhs: Date?, _ rhs: Date?) -> Date? {
  switch (lhs, rhs) {
  case (let lhs?, let rhs?): Swift.max(lhs, rhs)
  case (let lhs?, nil): lhs
  case (nil, let rhs): rhs
  case (nil, nil): nil
  }
}
