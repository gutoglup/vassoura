import Foundation
import LogKit
import SQLite3

/// A folder as remembered from the last scan.
public struct IndexedFolder: Equatable, Identifiable, Sendable {
  public let id: FolderNode.ID
  public let name: String
  public let totalBytes: Int64
  public let lastModified: Date?
  public let lastAccessed: Date?
  /// Folders directly inside this one.
  public let childCount: Int
  /// The scan couldn't list it, so its size is unknown.
  public let isUnreadable: Bool

  public init(
    id: FolderNode.ID, name: String, totalBytes: Int64, lastModified: Date?, lastAccessed: Date?,
    childCount: Int = 0, isUnreadable: Bool = false
  ) {
    self.id = id
    self.name = name
    self.totalBytes = totalBytes
    self.lastModified = lastModified
    self.lastAccessed = lastAccessed
    self.childCount = childCount
    self.isUnreadable = isUnreadable
  }
}

/// What a search of the index does with a folder.
public enum FolderVisit: Sendable {
  /// Report it, and don't look inside.
  case take
  /// Neither report it nor look inside.
  case skip
  /// Look inside.
  case descend
  /// Report it and look inside too.
  case takeAndDescend
}

/// A folder reported by a search of the index.
public struct FoundFolder: Equatable, Sendable {
  /// Folder names from the scan root.
  public let path: [String]
  public let totalBytes: Int64
  public let lastModified: Date?
  public let lastAccessed: Date?

  public init(path: [String], totalBytes: Int64, lastModified: Date?, lastAccessed: Date?) {
    self.path = path
    self.totalBytes = totalBytes
    self.lastModified = lastModified
    self.lastAccessed = lastAccessed
  }
}

/// What the app needs to show the last scan without reading the disk again.
public struct IndexedScan: Equatable, Sendable {
  public let root: URL
  /// When the last full scan ended.
  public let finishedAt: Date
  /// When what is stored last changed: a full scan or an update.
  public let updatedAt: Date
  public let totalBytes: Int64
  public let unreadableCount: Int
  /// The folders directly inside `root`, largest first. Deeper levels stay
  /// in the index until a screen asks for them.
  public let folders: [IndexedFolder]

  public init(
    root: URL, finishedAt: Date, totalBytes: Int64, unreadableCount: Int, folders: [IndexedFolder],
    updatedAt: Date? = nil
  ) {
    self.root = root
    self.finishedAt = finishedAt
    self.updatedAt = updatedAt ?? finishedAt
    self.totalBytes = totalBytes
    self.unreadableCount = unreadableCount
    self.folders = folders
  }
}

/// The last scan, stored in a local SQLite file.
///
/// The file is a cache: it can always be rebuilt by scanning again. It holds
/// folder names, so it stays private to the user and out of backups.
actor ScanIndex {
  /// Bump when the schema changes; older files are rebuilt.
  static let schemaVersion: Int32 = 2

  let file: URL
  /// Files at least this big are kept. Tests lower it.
  let largeFileThreshold: Int64

  init(file: URL, largeFileThreshold: Int64 = LargeFile.threshold) {
    self.file = file
    self.largeFileThreshold = largeFileThreshold
  }

  static var defaultFile: URL {
    URL.applicationSupportDirectory.appending(path: "Vassoura/scan-index.sqlite")
  }

  nonisolated func load() async throws -> IndexedScan? {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
    let database = try open()
    guard try database.integer("PRAGMA user_version") == Self.schemaVersion else { return nil }

    let folders = try children(of: 0, in: database)
    // Kept apart from `scan`, so that an index without it still opens.
    let updated = try hasCursor(database)
      ? database.rows("SELECT updated_at FROM sync") { $0.date(0) }.first ?? nil
      : nil
    return try database.rows("SELECT root, finished_at, total_bytes, unreadable_count FROM scan") { row in
      IndexedScan(
        root: URL(filePath: row.text(0), directoryHint: .isDirectory),
        finishedAt: row.date(1) ?? .distantPast,
        totalBytes: row.integer(2),
        unreadableCount: Int(row.integer(3)),
        folders: folders,
        updatedAt: updated
      )
    }.first
  }

  /// The folders inside the one reached by following `path` from the root,
  /// largest first. Empty if the stored scan has no such folder.
  nonisolated func children(of path: [String]) async throws -> [IndexedFolder] {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return [] }
    let database = try open()
    guard try database.integer("PRAGMA user_version") == Self.schemaVersion else { return [] }

    var parent: Int64 = 0
    for name in path {
      let found = try database.rows(
        "SELECT id FROM folder WHERE parent_id = ? AND name = ?", [.integer(parent), .text(name)]
      ) { $0.integer(0) }
      guard let id = found.first else { return [] }
      parent = id
    }
    return try children(of: parent, in: database)
  }

  /// Walks the whole stored scan, asking `visit` what to do with each folder.
  ///
  /// The index is read in one query and walked outside the actor, so a long
  /// search neither blocks the list nor holds the file while a scan is saved.
  nonisolated func find(_ visit: @Sendable ([String]) -> FolderVisit) async throws -> [FoundFolder] {
    let children = try allFolders()
    var found: [FoundFolder] = []
    var pending: [(id: Int64, path: [String])] = [(0, [])]
    while let parent = pending.popLast() {
      try Task.checkCancellation()
      for child in children[parent.id] ?? [] {
        let path = parent.path + [child.name]
        let choice = visit(path)
        if choice == .take || choice == .takeAndDescend {
          found.append(
            FoundFolder(
              path: path, totalBytes: child.totalBytes,
              lastModified: child.lastModified, lastAccessed: child.lastAccessed
            )
          )
        }
        if choice == .descend || choice == .takeAndDescend {
          pending.append((Int64(child.id), path))
        }
      }
    }
    return found
  }

  /// Every folder of the stored scan, grouped by parent.
  nonisolated private func allFolders() throws -> [Int64: [IndexedFolder]] {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return [:] }
    let database = try open()
    guard try database.integer("PRAGMA user_version") == Self.schemaVersion else { return [:] }
    let rows = try database.rows(
      """
      SELECT id, name, total_bytes, last_modified, last_accessed, parent_id
      FROM folder WHERE parent_id IS NOT NULL
      """
    ) { row in
      (
        parent: row.integer(5),
        folder: IndexedFolder(
          id: Int(row.integer(0)),
          name: row.text(1),
          totalBytes: row.integer(2),
          lastModified: row.date(3),
          lastAccessed: row.date(4)
        )
      )
    }
    return Dictionary(grouping: rows, by: \.parent).mapValues { $0.map(\.folder) }
  }

  nonisolated func children(of parent: Int64, in database: SQLiteDatabase) throws -> [IndexedFolder] {
    try database.rows(
      """
      SELECT id, name, total_bytes, last_modified, last_accessed,
        (SELECT COUNT(*) FROM folder AS child WHERE child.parent_id = folder.id), unreadable
      FROM folder WHERE parent_id = ? ORDER BY total_bytes DESC, name
      """,
      [.integer(parent)]
    ) { row in
      IndexedFolder(
        id: Int(row.integer(0)),
        name: row.text(1),
        totalBytes: row.integer(2),
        lastModified: row.date(3),
        lastAccessed: row.date(4),
        childCount: Int(row.integer(5)),
        isUnreadable: row.integer(6) != 0
      )
    }
  }

  /// Replaces the stored scan. A damaged file is thrown away and rebuilt.
  func save(_ result: ScanResult, finishedAt: Date, cursor: EventCursor? = nil) throws {
    do {
      try write(result, finishedAt: finishedAt, cursor: cursor)
    } catch let error as SQLiteError where error.isDamagedFile {
      ModuleLog.scan.failure("The scan index is damaged and is rebuilt", error)
      try FileManager.default.removeItem(at: file)
      try write(result, finishedAt: finishedAt, cursor: cursor)
    }
  }

  /// Where to read changes from. `nil` if the stored scan can't be updated.
  nonisolated func cursor() async throws -> EventCursor? {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
    let database = try open()
    guard try database.integer("PRAGMA user_version") == Self.schemaVersion, try hasCursor(database) else {
      return nil
    }
    return try database.rows("SELECT event_id, volume FROM sync WHERE volume <> ''") { row in
      EventCursor(eventID: UInt64(bitPattern: row.integer(0)), volume: row.text(1))
    }.first
  }

  nonisolated private func hasCursor(_ database: SQLiteDatabase) throws -> Bool {
    try database.integer("SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'sync'") > 0
  }

  private func write(_ result: ScanResult, finishedAt: Date, cursor: EventCursor?) throws {
    let database = try open()
    // One transaction: a crash or a cancel leaves the previous scan intact.
    try database.execute("BEGIN IMMEDIATE")
    try createTables(in: database)
    try database.run(
      "INSERT INTO scan VALUES (?, ?, ?, ?, ?, ?, ?)",
      [
        .text(result.root.path(percentEncoded: false)),
        .date(finishedAt),
        .integer(result.totalBytes),
        .integer(result.approximateBytes),
        .integer(result.purgeableBytes),
        .integer(Int64(result.fileCount)),
        .integer(Int64(result.unreadable.count)),
      ]
    )
    let insert = try database.prepare(Self.insertFolder)
    for folder in result.folders {
      try insert.run(Self.values(of: folder, id: folder.id, parent: folder.parentID, name: folder.name))
    }
    try Self.markUnreadableAndLinks(of: result, firstID: 0, in: database)
    if let cursor {
      try database.run(
        "INSERT INTO sync VALUES (?, ?, ?)",
        [.integer(Int64(bitPattern: cursor.eventID)), .text(cursor.volume), .date(finishedAt)]
      )
    }
    try database.execute("CREATE INDEX folder_by_parent ON folder (parent_id, total_bytes DESC)")
    try database.execute("PRAGMA user_version = \(Self.schemaVersion)")
    try database.execute("COMMIT")
  }

  static let insertFolder = """
    INSERT INTO folder (
      id, parent_id, name, own_bytes, total_bytes, approximate_bytes, purgeable_bytes, file_count,
      last_modified, last_accessed, file_id, own_approximate_bytes, own_purgeable_bytes,
      own_modified, own_accessed
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    """

  static func values(of folder: FolderNode, id: Int, parent: Int?, name: String) -> [SQLiteValue] {
    [
      .integer(Int64(id)),
      parent.map { .integer(Int64($0)) } ?? .null,
      .text(name),
      .integer(folder.ownBytes),
      .integer(folder.totalBytes),
      .integer(folder.approximateBytes),
      .integer(folder.purgeableBytes),
      .integer(Int64(folder.fileCount)),
      .date(folder.lastModified),
      .date(folder.lastAccessed),
      .integer(Int64(bitPattern: folder.fileID)),
      .integer(folder.own.approximateBytes),
      .integer(folder.own.purgeableBytes),
      .date(folder.own.lastModified),
      .date(folder.own.lastAccessed),
    ]
  }

  /// What a scan found besides sizes, for folders stored from `firstID` on.
  static func markUnreadableAndLinks(of result: ScanResult, firstID: Int, in database: SQLiteDatabase) throws {
    for folder in result.unreadable {
      try database.run("UPDATE folder SET unreadable = 1 WHERE id = ?", [.integer(Int64(firstID + folder.folderID))])
    }
    for link in result.links {
      try insertLink(link.file, folder: Int64(firstID + link.folderID), in: database)
    }
    for file in result.largeFiles {
      try insertLargeFile(file, folder: Int64(firstID + file.folderID), in: database)
    }
  }

  static func insertLargeFile(_ file: LargeFile, folder: Int64, in database: SQLiteDatabase) throws {
    try database.run(
      "INSERT INTO large_file VALUES (?, ?, ?, ?, ?)",
      [
        .integer(folder), .text(file.name), .integer(file.allocatedBytes), .date(file.lastModified),
        .date(file.lastAccessed),
      ]
    )
  }

  static func insertLink(_ file: FileKey, folder: Int64, in database: SQLiteDatabase) throws {
    try database.run(
      "INSERT OR IGNORE INTO link VALUES (?, ?, ?)",
      [.integer(Int64(file.device)), .integer(Int64(bitPattern: file.fileID)), .integer(folder)]
    )
  }

  private func createTables(in database: SQLiteDatabase) throws {
    try database.execute("DROP TABLE IF EXISTS scan")
    try database.execute("DROP TABLE IF EXISTS folder")
    try database.execute("DROP TABLE IF EXISTS link")
    try database.execute("DROP TABLE IF EXISTS sync")
    try database.execute("DROP TABLE IF EXISTS large_file")
    try createUpdateTables(in: database)
    try database.execute(
      """
      CREATE TABLE scan (
        root TEXT NOT NULL,
        finished_at REAL NOT NULL,
        total_bytes INTEGER NOT NULL,
        approximate_bytes INTEGER NOT NULL,
        purgeable_bytes INTEGER NOT NULL,
        file_count INTEGER NOT NULL,
        unreadable_count INTEGER NOT NULL
      )
      """
    )
    // `owner` and `rule_id` stay empty until the rules engine fills them.
    try database.execute(
      """
      CREATE TABLE folder (
        id INTEGER PRIMARY KEY,
        parent_id INTEGER,
        name TEXT NOT NULL,
        own_bytes INTEGER NOT NULL,
        total_bytes INTEGER NOT NULL,
        approximate_bytes INTEGER NOT NULL,
        purgeable_bytes INTEGER NOT NULL,
        file_count INTEGER NOT NULL,
        last_modified REAL,
        last_accessed REAL,
        owner TEXT,
        rule_id TEXT,
        file_id INTEGER NOT NULL,
        own_approximate_bytes INTEGER NOT NULL,
        own_purgeable_bytes INTEGER NOT NULL,
        own_modified REAL,
        own_accessed REAL,
        unreadable INTEGER NOT NULL DEFAULT 0
      )
      """
    )
  }

  /// What updating the scan needs besides the folders.
  private func createUpdateTables(in database: SQLiteDatabase) throws {
    try database.execute("CREATE TABLE sync (event_id INTEGER NOT NULL, volume TEXT NOT NULL, updated_at REAL)")
    try database.execute(
      """
      CREATE TABLE link (
        device INTEGER NOT NULL, file_id INTEGER NOT NULL, folder_id INTEGER NOT NULL,
        PRIMARY KEY (device, file_id)
      );
      CREATE INDEX link_by_folder ON link (folder_id);
      CREATE TABLE large_file (
        folder_id INTEGER NOT NULL, name TEXT NOT NULL, allocated_bytes INTEGER NOT NULL,
        last_modified REAL, last_accessed REAL
      );
      CREATE INDEX large_file_by_folder ON large_file (folder_id)
      """
    )
  }

  nonisolated func open() throws -> SQLiteDatabase {
    var directory = file.deletingLastPathComponent()
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
    )
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)

    let database = try SQLiteDatabase(path: file.path(percentEncoded: false))
    // In WAL mode a reader and a writer don't wait for each other: a read
    // sees the last saved scan while a save or an update is in progress.
    try database.execute("PRAGMA journal_mode = WAL")
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false)
    )
    return database
  }
}
