import Foundation

/// Walks a folder tree with a queue of folders instead of recursion.
///
/// Up to `maxConcurrentReads` folders are read at the same time by a task
/// group. Workers only read; a single coordinating task merges their results,
/// so the totals need no locks. Hard links are counted once, symlinks are
/// never followed, and folders that cannot be read are reported.
struct Scanner: Sendable {
  let request: ScanRequest
  let report: @Sendable (ScanProgress) -> Void

  private struct FolderRead: Sendable {
    let folderID: FolderNode.ID
    let url: URL
    let outcome: Result<[RawEntry], DirectoryReader.ReadFailure>
  }

  private struct FileKey: Hashable {
    let device: UInt32
    let fileID: UInt64
  }

  /// Everything the coordinating task accumulates. Only that task touches it.
  private struct State {
    var folders: [FolderNode]
    var pending: [FolderNode.ID] = [0]
    var unreadable: [UnreadableFolder] = []
    var progress = ScanProgress()
    var seenLinks: Set<FileKey> = []
    let rootDevice: UInt32?
    let crossesVolumes: Bool

    mutating func apply(_ read: FolderRead) {
      progress.foldersScanned += 1
      progress.currentFolder = read.url
      switch read.outcome {
      case .failure(let failure):
        unreadable.append(UnreadableFolder(url: read.url, reason: Scanner.reason(for: failure.code)))
      case .success(let entries):
        for entry in entries { merge(entry, into: read.folderID) }
      }
    }

    private mutating func merge(_ entry: RawEntry, into folderID: FolderNode.ID) {
      switch entry.kind {
      case .directory:
        // Never cross onto another volume unless asked to.
        if !crossesVolumes, let rootDevice, entry.device != rootDevice { return }
        let id = folders.count
        let url = folders[folderID].url.appending(path: entry.name, directoryHint: .isDirectory)
        var child = FolderNode(id: id, parentID: folderID, url: url)
        child.lastModified = entry.modified
        folders.append(child)
        folders[folderID].childIDs.append(id)
        pending.append(id)

      case .file, .symlink, .other:
        addFile(entry, to: folderID)
      }
    }

    private mutating func addFile(_ entry: RawEntry, to folderID: FolderNode.ID) {
      // A symlink is a small file of its own: its target is never followed.
      var bytes = entry.allocatedBytes
      if entry.kind == .file, entry.linkCount > 1,
         !seenLinks.insert(FileKey(device: entry.device, fileID: entry.fileID)).inserted {
        bytes = 0 // another name of a file already counted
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
    }
  }

  func run() async throws -> ScanResult {
    let clock = ContinuousClock()
    let started = clock.now
    let rootURL = request.root.standardizedFileURL
    var state = State(
      folders: [FolderNode(id: 0, parentID: nil, url: rootURL)],
      rootDevice: Self.device(of: rootURL.path),
      crossesVolumes: request.crossesVolumes
    )
    var lastReport = clock.now
    var inFlight = 0

    try await withThrowingTaskGroup(of: FolderRead.self) { group in
      func launchReads() {
        while inFlight < request.maxConcurrentReads, let id = state.pending.popLast() {
          let url = state.folders[id].url
          inFlight += 1
          group.addTask {
            FolderRead(folderID: id, url: url, outcome: DirectoryReader.read(url.path))
          }
        }
      }
      launchReads()

      while let read = try await group.next() {
        inFlight -= 1
        try Task.checkCancellation()
        state.apply(read)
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
      duration: clock.now - started
    )
  }

  /// Folders are appended after their parent, so walking backwards sees every
  /// child before its parent.
  private static func rollUp(_ folders: inout [FolderNode]) {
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

  private static func device(of path: String) -> UInt32? {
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
