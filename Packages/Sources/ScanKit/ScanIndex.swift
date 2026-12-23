import Foundation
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

  public init(
    id: FolderNode.ID, name: String, totalBytes: Int64, lastModified: Date?, lastAccessed: Date?,
    childCount: Int = 0
  ) {
    self.id = id
    self.name = name
    self.totalBytes = totalBytes
    self.lastModified = lastModified
    self.lastAccessed = lastAccessed
    self.childCount = childCount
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
  public let finishedAt: Date
  public let totalBytes: Int64
  public let unreadableCount: Int
  /// The folders directly inside `root`, largest first. Deeper levels stay
  /// in the index until a screen asks for them.
  public let folders: [IndexedFolder]

  public init(root: URL, finishedAt: Date, totalBytes: Int64, unreadableCount: Int, folders: [IndexedFolder]) {
    self.root = root
    self.finishedAt = finishedAt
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
  static let schemaVersion: Int32 = 1

  let file: URL

  init(file: URL) {
    self.file = file
  }

  static var defaultFile: URL {
    URL.applicationSupportDirectory.appending(path: "Vassoura/scan-index.sqlite")
  }

  func load() throws -> IndexedScan? {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
    let database = try open()
    guard try database.integer("PRAGMA user_version") == Self.schemaVersion else { return nil }

    let folders = try children(of: 0, in: database)
    return try database.rows("SELECT root, finished_at, total_bytes, unreadable_count FROM scan") { row in
      IndexedScan(
        root: URL(filePath: row.text(0), directoryHint: .isDirectory),
        finishedAt: row.date(1) ?? .distantPast,
        totalBytes: row.integer(2),
        unreadableCount: Int(row.integer(3)),
        folders: folders
      )
    }.first
  }

  /// The folders inside the one reached by following `path` from the root,
  /// largest first. Empty if the stored scan has no such folder.
  func children(of path: [String]) throws -> [IndexedFolder] {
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
    let children = try await allFolders()
    var found: [FoundFolder] = []
    var pending: [(id: Int64, path: [String])] = [(0, [])]
    while let parent = pending.popLast() {
      try Task.checkCancellation()
      for child in children[parent.id] ?? [] {
        let path = parent.path + [child.name]
        switch visit(path) {
        case .take:
          found.append(
            FoundFolder(
              path: path, totalBytes: child.totalBytes,
              lastModified: child.lastModified, lastAccessed: child.lastAccessed
            )
          )
        case .descend:
          pending.append((Int64(child.id), path))
        case .skip:
          break
        }
      }
    }
    return found
  }

  /// Every folder of the stored scan, grouped by parent.
  private func allFolders() throws -> [Int64: [IndexedFolder]] {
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

  private func children(of parent: Int64, in database: SQLiteDatabase) throws -> [IndexedFolder] {
    try database.rows(
      """
      SELECT id, name, total_bytes, last_modified, last_accessed,
        (SELECT COUNT(*) FROM folder AS child WHERE child.parent_id = folder.id)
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
        childCount: Int(row.integer(5))
      )
    }
  }

  /// Replaces the stored scan. A damaged file is thrown away and rebuilt.
  func save(_ result: ScanResult, finishedAt: Date) throws {
    do {
      try write(result, finishedAt: finishedAt)
    } catch let error as SQLiteError where error.isDamagedFile {
      try FileManager.default.removeItem(at: file)
      try write(result, finishedAt: finishedAt)
    }
  }

  private func write(_ result: ScanResult, finishedAt: Date) throws {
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
    let insert = try database.prepare(
      "INSERT INTO folder VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, NULL)"
    )
    for folder in result.folders {
      try insert.run([
        .integer(Int64(folder.id)),
        folder.parentID.map { .integer(Int64($0)) } ?? .null,
        .text(folder.name),
        .integer(folder.ownBytes),
        .integer(folder.totalBytes),
        .integer(folder.approximateBytes),
        .integer(folder.purgeableBytes),
        .integer(Int64(folder.fileCount)),
        .date(folder.lastModified),
        .date(folder.lastAccessed),
      ])
    }
    try database.execute("CREATE INDEX folder_by_parent ON folder (parent_id, total_bytes DESC)")
    try database.execute("PRAGMA user_version = \(Self.schemaVersion)")
    try database.execute("COMMIT")
  }

  private func createTables(in database: SQLiteDatabase) throws {
    try database.execute("DROP TABLE IF EXISTS scan")
    try database.execute("DROP TABLE IF EXISTS folder")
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
        rule_id TEXT
      )
      """
    )
  }

  private func open() throws -> SQLiteDatabase {
    var directory = file.deletingLastPathComponent()
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
    )
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)

    let database = try SQLiteDatabase(path: file.path(percentEncoded: false))
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false)
    )
    return database
  }
}
