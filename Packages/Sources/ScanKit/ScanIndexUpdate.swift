import Foundation

/// What an update did to the stored scan.
public enum IndexUpdate: Equatable, Sendable {
  case unchanged
  case changed
  /// The stored scan can't be brought up to date: scan everything again.
  case needsFullScan
}

/// Reading again only what changed.
///
/// Only the folders named are read, plus what is new inside them. Their
/// ancestors are added up again from what is stored. A file with several names
/// is counted in one folder: if that name goes away, the others are only
/// counted again by the next full scan.
extension ScanIndex {
  /// A full scan corrects what updates can't see, at least this often.
  static let fullScanAfter: TimeInterval = 7 * 24 * 60 * 60
  /// Beyond this, scanning everything is as quick.
  static let maxChangedFolders = 5_000

  func update(_ changes: FileChanges, at date: Date) throws -> IndexUpdate {
    guard try cursor() != nil, let scan = try load() else { return .needsFullScan }
    guard date.timeIntervalSince(scan.finishedAt) < Self.fullScanAfter,
      !changes.subtrees.contains([]),
      changes.folders.count + changes.subtrees.count <= Self.maxChangedFolders
    else { return .needsFullScan }

    let database = try open()
    // One transaction: a failure or a cancel leaves the stored scan as it was.
    try database.execute("BEGIN IMMEDIATE")
    var update = try Update(database: database, root: scan.root, largeFileThreshold: largeFileThreshold)

    // A folder that couldn't be read may be readable now, and says nothing.
    var subtrees = changes.subtrees
    for id in try database.rows("SELECT id FROM folder WHERE unreadable = 1", [], { $0.integer(0) }) {
      // Not a media library: trying it would ask the person for access.
      let path = try update.path(of: id)
      if !isMediaLibrary(path) { subtrees.insert(path) }
    }
    guard !subtrees.contains([]) else { return .needsFullScan }

    let all = changes.folders.union(subtrees).sorted { ($0.count, $0.joined()) < ($1.count, $1.joined()) }
    for path in all {
      try Task.checkCancellation()
      guard try update.read(path, everything: subtrees.contains(path)) else { return .needsFullScan }
    }
    try update.addUp()

    try database.run(
      "UPDATE sync SET event_id = ?, volume = ?",
      [.integer(Int64(bitPattern: changes.cursor.eventID)), .text(changes.cursor.volume)]
    )
    if update.hasChanges {
      try database.run("UPDATE sync SET updated_at = ?", [.date(date)])
    }
    try database.execute("COMMIT")
    return update.hasChanges ? .changed : .unchanged
  }

  /// Reads again only what a cleanup changed, without the history of changes:
  /// it also works where there is none, as with only some folders granted.
  ///
  /// Nothing above a cleaned folder is listed, so the app is never led to a
  /// folder it may not read. The place to read changes from is left as it is.
  func refresh(cleaned: [[String]], trash: [String]?, at date: Date) throws -> IndexUpdate {
    guard let scan = try load() else { return .needsFullScan }
    let database = try open()
    // An index from before updates has nowhere to say that it changed.
    guard try database.integer("SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'sync'") > 0
    else { return .needsFullScan }
    try database.execute("BEGIN IMMEDIATE")
    var update = try Update(database: database, root: scan.root, largeFileThreshold: largeFileThreshold)

    for path in cleaned.sorted(by: { $0.count < $1.count }) where !path.isEmpty {
      try Task.checkCancellation()
      try update.reread(path, everything: true)
    }
    if let trash, !trash.isEmpty { try update.reread(trash, everything: false) }
    try update.addUp()

    if update.hasChanges {
      if try database.integer("SELECT COUNT(*) FROM sync") == 0 {
        // No volume: only the date, never a place to read changes from.
        try database.run("INSERT INTO sync VALUES (0, '', ?)", [.date(date)])
      } else {
        try database.run("UPDATE sync SET updated_at = ?", [.date(date)])
      }
    }
    try database.execute("COMMIT")
    return update.hasChanges ? .changed : .unchanged
  }
}

private struct Update {
  let database: SQLiteDatabase
  let root: URL
  let largeFileThreshold: Int64
  /// Folders whose totals may be wrong now, with their depth.
  private var dirty: [Int64: Int] = [:]
  private(set) var hasChanges = false
  /// Files with a link in the index, read once: a folder can't load them again.
  private var counted: Set<FileKey>

  init(database: SQLiteDatabase, root: URL, largeFileThreshold: Int64) throws {
    self.database = database
    self.root = root
    self.largeFileThreshold = largeFileThreshold
    counted = Set(try database.rows("SELECT device, file_id FROM link") {
      FileKey(device: UInt32(truncatingIfNeeded: $0.integer(0)), fileID: UInt64(bitPattern: $0.integer(1)))
    })
  }

  /// Reads the folder at `path`, or the closest stored folder above it that is
  /// still there. False if not even the root can be read.
  mutating func read(_ path: [String], everything: Bool) throws -> Bool {
    var ids: [Int64] = [0]
    for (depth, name) in path.enumerated() {
      guard let id = try child(name, of: ids[ids.count - 1]) else { break }
      ids.append(id)
      // Only a full scan, which knows whether it may ask, reads a media library.
      // What is stored for it stays until then, measured or not.
      if isMediaLibrary(Array(path.prefix(depth + 1))) { return true }
    }
    // A folder not stored yet is found by reading the one above it.
    var readEverything = everything && ids.count == path.count + 1
    while let id = ids.last {
      let url = path.prefix(ids.count - 1).reduce(root) {
        $0.appending(path: $1, directoryHint: .isDirectory)
      }
      switch DirectoryReader.read(url.path(percentEncoded: false)) {
      case .success(let entries):
        try store(entries, in: id, at: url, everything: readEverything)
      case .failure(let failure) where failure.code == ENOENT || failure.code == ENOTDIR:
        ids.removeLast()
        readEverything = false
        continue
      case .failure:
        guard id != 0 else { return false }
        try storeUnreadable(id)
      }
      for (depth, ancestor) in ids.enumerated() { dirty[ancestor] = depth }
      return true
    }
    return false
  }

  /// Reads the folder at `path` and nothing above it. A folder that is gone is
  /// forgotten. One that isn't stored is added if the one above it is stored and
  /// it can be listed, as the first item in the Trash may need.
  mutating func reread(_ path: [String], everything: Bool) throws {
    var ids: [Int64] = [0]
    for (depth, name) in path.enumerated() {
      // What is in a media library is only read by a full scan.
      if isMediaLibrary(Array(path.prefix(depth + 1))) { return }
      guard let id = try child(name, of: ids[ids.count - 1]) else { break }
      ids.append(id)
    }
    let url = path.reduce(root) { $0.appending(path: $1, directoryHint: .isDirectory) }
    let listing = DirectoryReader.read(url.path(percentEncoded: false))

    if ids.count == path.count {
      guard case .success = listing else { return }
      try add(url, to: ids[ids.count - 1])
    } else if ids.count == path.count + 1, let id = ids.last {
      switch listing {
      case .success(let entries):
        try store(entries, in: id, at: url, everything: everything)
      case .failure(let failure) where failure.code == ENOENT || failure.code == ENOTDIR:
        try remove(id)
        ids.removeLast()
      case .failure:
        try storeUnreadable(id)
      }
    } else {
      return
    }
    for (depth, id) in ids.enumerated() { dirty[id] = depth }
  }

  /// Totals of every folder touched, deepest first.
  mutating func addUp() throws {
    for (id, _) in dirty.sorted(by: { $0.value > $1.value }) {
      try database.run(
        """
        UPDATE folder SET (total_bytes, approximate_bytes, purgeable_bytes, last_modified, last_accessed) = (
          SELECT
            folder.own_bytes + COALESCE(SUM(c.total_bytes), 0),
            folder.own_approximate_bytes + COALESCE(SUM(c.approximate_bytes), 0),
            folder.own_purgeable_bytes + COALESCE(SUM(c.purgeable_bytes), 0),
            NULLIF(MAX(COALESCE(folder.own_modified, -1e18), COALESCE(MAX(c.last_modified), -1e18)), -1e18),
            NULLIF(MAX(COALESCE(folder.own_accessed, -1e18), COALESCE(MAX(c.last_accessed), -1e18)), -1e18)
          FROM folder AS c WHERE c.parent_id = folder.id
        ) WHERE id = ?
        """,
        [.integer(id)]
      )
    }
    try database.execute(
      """
      UPDATE scan SET
        (total_bytes, approximate_bytes, purgeable_bytes) =
          (SELECT total_bytes, approximate_bytes, purgeable_bytes FROM folder WHERE id = 0),
        file_count = (SELECT SUM(file_count) FROM folder),
        unreadable_count = (SELECT SUM(unreadable) FROM folder)
      """
    )
  }

  func path(of id: Int64) throws -> [String] {
    var names: [String] = []
    var current = id
    while current != 0 {
      let row = try database.rows(
        "SELECT name, parent_id FROM folder WHERE id = ?", [.integer(current)]
      ) { ($0.text(0), $0.integer(1)) }.first
      guard let row else { break }
      names.append(row.0)
      current = row.1
    }
    return names.reversed()
  }

  private func child(_ name: String, of parent: Int64) throws -> Int64? {
    try database.rows(
      "SELECT id FROM folder WHERE parent_id = ? AND name = ?", [.integer(parent), .text(name)]
    ) { $0.integer(0) }.first
  }

  /// What the folder says by itself, to tell whether reading it changed anything.
  private func summary(of id: Int64) throws -> [String] {
    try database.rows(
      """
      SELECT own_bytes, own_approximate_bytes, own_purgeable_bytes, file_count, own_modified,
        own_accessed, unreadable
      FROM folder WHERE id = ?
      """,
      [.integer(id)]
    ) { row in (0..<7).map { row.text(Int32($0)) } }.first ?? []
  }

  private mutating func store(_ entries: [RawEntry], in id: Int64, at url: URL, everything: Bool) throws {
    let before = try summary(of: id)
    try deleteLinks("folder_id = ?", [.integer(id)])
    let device = Scanner.device(of: root.path(percentEncoded: false))
    var folders: [String: UInt64] = [:]
    var files: [RawEntry] = []
    for entry in entries {
      if entry.kind != .directory {
        files.append(entry)
      } else if device == nil || entry.device == device {
        folders[entry.name] = entry.fileID
      }
    }
    try storeFiles(files, in: id, at: url)
    if try summary(of: id) != before { hasChanges = true }
    try storeFolders(folders, in: id, at: url, everything: everything)
  }

  /// What the folder holds itself.
  private mutating func storeFiles(_ files: [RawEntry], in id: Int64, at url: URL) throws {
    var own = FolderNode(id: 0, parentID: nil, name: url.lastPathComponent)
    var info = stat()
    if lstat(url.path(percentEncoded: false), &info) == 0 {
      own.lastModified = Scanner.modified(info)
    }
    try database.run("DELETE FROM large_file WHERE folder_id = ?", [.integer(id)])
    let listsLargeFiles = try !insidePackage(id)
    for entry in files {
      var bytes = entry.allocatedBytes
      if entry.kind == .file, entry.linkCount > 1 {
        let key = FileKey(device: entry.device, fileID: entry.fileID)
        if counted.insert(key).inserted {
          try ScanIndex.insertLink(key, folder: id, in: database)
        } else {
          bytes = 0 // another name of a file already counted
        }
      }
      own.fileCount += 1
      if entry.isPurgeable {
        own.purgeableBytes += bytes
      } else {
        own.ownBytes += bytes
        if entry.mayShareBlocks { own.approximateBytes += bytes }
        if entry.kind == .file, bytes >= largeFileThreshold, listsLargeFiles {
          try ScanIndex.insertLargeFile(
            LargeFile(
              folderID: 0, name: entry.name, allocatedBytes: bytes,
              lastModified: entry.modified, lastAccessed: entry.accessed
            ),
            folder: id, in: database
          )
        }
      }
      own.lastModified = [own.lastModified, entry.modified].compactMap { $0 }.max()
      own.lastAccessed = [own.lastAccessed, entry.accessed].compactMap { $0 }.max()
    }
    try database.run(
      """
      UPDATE folder SET own_bytes = ?, own_approximate_bytes = ?, own_purgeable_bytes = ?, file_count = ?,
        own_modified = ?, own_accessed = ?, unreadable = 0
      WHERE id = ?
      """,
      [
        .integer(own.ownBytes), .integer(own.approximateBytes), .integer(own.purgeableBytes),
        .integer(Int64(own.fileCount)), .date(own.lastModified), .date(own.lastAccessed), .integer(id),
      ]
    )
  }

  /// Forgets the folders that are gone and scans the new ones. `found` are the
  /// names on disk, with their inodes.
  private mutating func storeFolders(
    _ found: [String: UInt64], in id: Int64, at url: URL, everything: Bool
  ) throws {
    var new = found
    let stored = try database.rows(
      "SELECT id, name, file_id FROM folder WHERE parent_id = ?", [.integer(id)]
    ) { (id: $0.integer(0), name: $0.text(1), fileID: UInt64(bitPattern: $0.integer(2))) }
    let relative = Array(url.pathComponents.dropFirst(root.pathComponents.count))
    for child in stored {
      // Reading its parent again keeps what is stored for a media library.
      if new[child.name] != nil, isMediaLibrary(relative + [child.name]) {
        new[child.name] = nil
        continue
      }
      // The same name may belong to another folder now.
      if !everything, new[child.name] == child.fileID {
        new[child.name] = nil
      } else {
        try remove(child.id)
      }
    }
    for name in new.keys.sorted() {
      try add(url.appending(path: name, directoryHint: .isDirectory), to: id)
    }
  }

  private mutating func storeUnreadable(_ id: Int64) throws {
    let before = try summary(of: id)
    for child in try database.rows("SELECT id FROM folder WHERE parent_id = ?", [.integer(id)], { $0.integer(0) }) {
      try remove(child)
    }
    try deleteLinks("folder_id = ?", [.integer(id)])
    try database.run("DELETE FROM large_file WHERE folder_id = ?", [.integer(id)])
    try database.run(
      """
      UPDATE folder SET own_bytes = 0, own_approximate_bytes = 0, own_purgeable_bytes = 0, file_count = 0,
        own_accessed = NULL, unreadable = 1
      WHERE id = ?
      """,
      [.integer(id)]
    )
    if try summary(of: id) != before { hasChanges = true }
  }

  /// Whether the folder `id` is a package or lies inside one. Packages are
  /// stored, but their files are not listed.
  private func insidePackage(_ id: Int64) throws -> Bool {
    var current = id
    while current != 0 {
      let row = try database.rows("SELECT parent_id, name FROM folder WHERE id = ?", [.integer(current)]) {
        (parent: $0.integer(0), name: $0.text(1))
      }
      guard let folder = row.first else { return false }
      if isPackageName(folder.name) { return true }
      current = folder.parent
    }
    return false
  }

  /// Deletes the links matching `condition`, and forgets their files in `counted`.
  private mutating func deleteLinks(_ condition: String, _ arguments: [SQLiteValue], with common: String = "") throws {
    let keys = try database.rows("\(common) SELECT device, file_id FROM link WHERE \(condition)", arguments) {
      FileKey(device: UInt32(truncatingIfNeeded: $0.integer(0)), fileID: UInt64(bitPattern: $0.integer(1)))
    }
    for key in keys { counted.remove(key) }
    try database.run("\(common) DELETE FROM link WHERE \(condition)", arguments)
  }

  /// Forgets a folder and everything stored below it. Only the index changes.
  private mutating func remove(_ id: Int64) throws {
    let below = """
      WITH RECURSIVE below(id) AS (
        SELECT ? UNION ALL SELECT folder.id FROM folder JOIN below ON folder.parent_id = below.id
      )
      """
    let ids = try database.rows("\(below) SELECT id FROM below", [.integer(id)]) { $0.integer(0) }
    for removed in ids { dirty[removed] = nil }
    try deleteLinks("folder_id IN below", [.integer(id)], with: below)
    try database.run("\(below) DELETE FROM large_file WHERE folder_id IN below", [.integer(id)])
    try database.run("\(below) DELETE FROM folder WHERE id IN below", [.integer(id)])
    hasChanges = true
  }

  /// Scans a folder that is not stored yet and stores it below `parent`.
  private mutating func add(_ url: URL, to parent: Int64) throws {
    let relative = Array(url.pathComponents.dropFirst(root.pathComponents.count))
    if isMediaLibrary(relative) {
      try database.run(
        ScanIndex.insertFolder,
        ScanIndex.values(
          of: FolderNode(id: 0, parentID: nil, name: url.lastPathComponent),
          id: Int(try database.rows("SELECT MAX(id) FROM folder", [], { $0.integer(0) }).first ?? 0) + 1,
          parent: Int(parent), name: url.lastPathComponent
        )
      )
      try database.run("UPDATE folder SET unreadable = 1 WHERE id = (SELECT MAX(id) FROM folder)", [])
      hasChanges = true
      return
    }
    var request = ScanRequest(root: url, skipsMediaLibraries: true)
    request.rootPath = relative
    request.largeFileThreshold = largeFileThreshold
    var tree = try Scanner(request: request) { _ in }.walk(counted: counted)
    let first = Int(try database.rows("SELECT MAX(id) FROM folder") { $0.integer(0) }.first ?? 0) + 1
    let insert = try database.prepare(ScanIndex.insertFolder)
    for folder in tree.folders {
      try insert.run(
        ScanIndex.values(
          of: folder, id: first + folder.id,
          parent: folder.parentID.map { first + $0 } ?? Int(parent), name: folder.name
        )
      )
    }
    // The subtree is stored, but a file inside a package is not listed.
    if try insidePackage(parent) || isPackageName(url.lastPathComponent) { tree.largeFiles = [] }
    try ScanIndex.markUnreadableAndLinks(of: tree, firstID: first, in: database)
    counted.formUnion(tree.links.map(\.file))
    hasChanges = true
  }
}
