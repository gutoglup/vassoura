import Foundation

/// How much of the disk Vassoura could read during a scan. Two scans with
/// different access are not compared: what was readable changed.
public enum ScanAccess: String, Equatable, Sendable {
  /// Not checked when the scan ran, so it can't be compared with anything.
  case unknown
  case granted
  case limited
}

/// The totals of one finished scan.
public struct ScanSnapshot: Equatable, Identifiable, Sendable {
  public let id: Int64
  public let finishedAt: Date
  public let root: URL
  public let totalBytes: Int64
  /// What could be swept then, once the rules have looked at the scan.
  public let sweepableBytes: Int64?
  public let unreadableCount: Int
  public let access: ScanAccess
  /// Bytes that may be shared with other files (clones), so the total is approximate.
  public let approximateBytes: Int64

  public init(
    id: Int64, finishedAt: Date, root: URL, totalBytes: Int64,
    sweepableBytes: Int64? = nil, unreadableCount: Int = 0, access: ScanAccess = .unknown,
    approximateBytes: Int64 = 0
  ) {
    self.id = id
    self.finishedAt = finishedAt
    self.root = root
    self.totalBytes = totalBytes
    self.sweepableBytes = sweepableBytes
    self.unreadableCount = unreadableCount
    self.access = access
    self.approximateBytes = approximateBytes
  }
}

/// Which scans to forget. The newest `limit` are kept; older ones are kept
/// only as the newest scan of their folder on their day, for `days` days.
enum ScanRetention {
  static func forgotten(
    _ scans: [ScanSnapshot], limit: Int, days: Int, now: Date, calendar: Calendar = .current
  ) -> [Int64] {
    let sorted = scans.sorted { $0.finishedAt > $1.finishedAt }
    var seenDays: Set<String> = []
    var forgotten: [Int64] = []
    for (index, scan) in sorted.enumerated() {
      if index < limit { continue }
      let age = now.timeIntervalSince(scan.finishedAt)
      let day = calendar.startOfDay(for: scan.finishedAt)
      let key = "\(scan.root.path(percentEncoded: false))|\(day.timeIntervalSinceReferenceDate)"
      if age > TimeInterval(days) * 86_400 || !seenDays.insert(key).inserted {
        forgotten.append(scan.id)
      }
    }
    return forgotten
  }
}

/// Past scans, in a local SQLite file only the person can read.
///
/// Unlike the scan index it can't be rebuilt, so a damaged file is never
/// thrown away.
actor ScanHistory {
  let file: URL
  /// Smaller folders are not kept: they can't change by enough to be listed.
  let minimumFolderBytes: Int64
  let limit: Int
  /// Past `limit`, one scan per folder and day is kept for this many days.
  let dailyDays: Int

  init(file: URL, minimumFolderBytes: Int64 = 10_000_000, limit: Int = 60, dailyDays: Int = 90) {
    self.file = file
    self.minimumFolderBytes = minimumFolderBytes
    self.limit = limit
    self.dailyDays = dailyDays
  }

  static var defaultFile: URL {
    URL.applicationSupportDirectory.appending(path: "Vassoura/scan-history.sqlite")
  }

  /// Newest first.
  func snapshots() throws -> [ScanSnapshot] {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return [] }
    return try read(try open())
  }

  /// Folder sizes of one scan, by path from the root joined by "/".
  func folders(of id: Int64) throws -> [String: Int64] {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return [:] }
    let rows = try open().rows("SELECT path, bytes FROM folder WHERE scan_id = ?", [.integer(id)]) {
      ($0.text(0), $0.integer(1))
    }
    return Dictionary(rows, uniquingKeysWith: { first, _ in first })
  }

  /// Adds a scan. One that says the same as the scan of the last hour takes
  /// its place, so that reopening the app doesn't fill the history.
  func record(_ result: ScanResult, finishedAt: Date, access: ScanAccess = .unknown) throws {
    let database = try open()
    let root = result.root.path(percentEncoded: false)
    let previous = try read(database).first { $0.root.path(percentEncoded: false) == root }

    try database.execute("BEGIN IMMEDIATE")
    if let previous, finishedAt.timeIntervalSince(previous.finishedAt) < 3600,
      previous.access == access,
      abs(result.totalBytes - previous.totalBytes) < ScanComparison.minimumChange {
      try remove(previous.id, from: database)
    }
    try database.run(
      """
      INSERT INTO scan (root, finished_at, total_bytes, unreadable_count, access, approximate_bytes)
      VALUES (?, ?, ?, ?, ?, ?)
      """,
      [
        .text(root), .date(finishedAt), .integer(result.totalBytes),
        .integer(Int64(result.unreadable.count)), .text(access.rawValue),
        .integer(result.approximateBytes),
      ]
    )
    let id = try database.rows("SELECT last_insert_rowid()") { $0.integer(0) }.first ?? 0
    try insertFolders(of: result, scan: id, into: database)
    for old in ScanRetention.forgotten(try read(database), limit: limit, days: dailyDays, now: finishedAt) {
      try remove(old, from: database)
    }
    try database.execute("COMMIT")
  }

  func setSweepable(_ bytes: Int64, finishedAt: Date) throws {
    try open().run(
      "UPDATE scan SET sweepable_bytes = ? WHERE finished_at = ?", [.integer(bytes), .date(finishedAt)]
    )
  }

  private func insertFolders(of result: ScanResult, scan: Int64, into database: SQLiteDatabase) throws {
    let insert = try database.prepare("INSERT INTO folder VALUES (?, ?, ?)")
    // Parents come before their children.
    var paths: [FolderNode.ID: String] = [:]
    for folder in result.folders {
      guard let parent = folder.parentID else {
        paths[folder.id] = ""
        continue
      }
      guard folder.totalBytes >= minimumFolderBytes, let above = paths[parent] else { continue }
      let path = above.isEmpty ? folder.name : "\(above)/\(folder.name)"
      paths[folder.id] = path
      try insert.run([.integer(scan), .text(path), .integer(folder.totalBytes)])
    }
  }

  private func read(_ database: SQLiteDatabase) throws -> [ScanSnapshot] {
    try database.rows(
      """
      SELECT id, finished_at, root, total_bytes, sweepable_bytes, unreadable_count, access,
        approximate_bytes
      FROM scan ORDER BY finished_at DESC
      """
    ) { row in
      ScanSnapshot(
        id: row.integer(0),
        finishedAt: row.date(1) ?? .distantPast,
        root: URL(filePath: row.text(2), directoryHint: .isDirectory),
        totalBytes: row.integer(3),
        sweepableBytes: row.isNull(4) ? nil : row.integer(4),
        unreadableCount: Int(row.integer(5)),
        access: ScanAccess(rawValue: row.text(6)) ?? .unknown,
        approximateBytes: row.integer(7)
      )
    }
  }

  private func remove(_ id: Int64, from database: SQLiteDatabase) throws {
    try database.run("DELETE FROM folder WHERE scan_id = ?", [.integer(id)])
    try database.run("DELETE FROM scan WHERE id = ?", [.integer(id)])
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
    try database.execute(
      """
      CREATE TABLE IF NOT EXISTS scan (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        root TEXT NOT NULL,
        finished_at REAL NOT NULL,
        total_bytes INTEGER NOT NULL,
        sweepable_bytes INTEGER,
        unreadable_count INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS folder (scan_id INTEGER NOT NULL, path TEXT NOT NULL, bytes INTEGER NOT NULL);
      CREATE INDEX IF NOT EXISTS folder_by_scan ON folder (scan_id)
      """
    )
    // Scans kept before access was recorded are "unknown", so they are never compared.
    let columns = try database.rows("SELECT name FROM pragma_table_info('scan')") { $0.text(0) }
    if !columns.contains("access") {
      try database.execute("ALTER TABLE scan ADD COLUMN access TEXT NOT NULL DEFAULT 'unknown'")
    }
    if !columns.contains("approximate_bytes") {
      try database.execute("ALTER TABLE scan ADD COLUMN approximate_bytes INTEGER NOT NULL DEFAULT 0")
    }
    return database
  }
}
