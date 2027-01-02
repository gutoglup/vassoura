import Foundation

/// A large file as the last scan saw it, with the folder it is in.
public struct IndexedLargeFile: Equatable, Identifiable, Sendable {
  /// Folder names from the scan root, then the file name.
  public let path: [String]
  public let allocatedBytes: Int64
  public let lastModified: Date?
  public let lastAccessed: Date?

  public var id: [String] { path }
  /// Names of the folders from the scan root to the file's folder.
  public var folderPath: ArraySlice<String> { path.dropLast() }
  public var name: String { path.last ?? "" }

  public init(path: [String], allocatedBytes: Int64, lastModified: Date?, lastAccessed: Date?) {
    self.path = path
    self.allocatedBytes = allocatedBytes
    self.lastModified = lastModified
    self.lastAccessed = lastAccessed
  }
}

extension ScanIndex {
  /// The large files in the folder reached by `path` and in all folders below
  /// it, largest first. Empty if the stored scan has no such folder.
  nonisolated func largeFiles(under path: [String]) async throws -> [IndexedLargeFile] {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return [] }
    let database = try open()
    guard try database.integer("PRAGMA user_version") == Self.schemaVersion else { return [] }

    var start: Int64 = 0
    for name in path {
      let found = try database.rows(
        "SELECT id FROM folder WHERE parent_id = ? AND name = ?", [.integer(start), .text(name)]
      ) { $0.integer(0) }
      guard let id = found.first else { return [] }
      start = id
    }
    let below = """
      WITH RECURSIVE below(id, path) AS (
        SELECT ?, '' UNION ALL
        SELECT folder.id, below.path || '/' || folder.name FROM folder JOIN below ON folder.parent_id = below.id
      )
      """
    let files = try database.rows(
      """
      \(below) SELECT below.path, large_file.name, large_file.allocated_bytes, large_file.last_modified,
        large_file.last_accessed FROM large_file JOIN below ON large_file.folder_id = below.id
      ORDER BY large_file.allocated_bytes DESC
      """, [.integer(start)]
    ) { row in
      (
        folders: row.text(0), name: row.text(1), bytes: row.integer(2),
        modified: row.date(3), accessed: row.date(4)
      )
    }
    return files.map { file in
      let inside = file.folders.split(separator: "/").map(String.init)
      return IndexedLargeFile(
        path: path + inside + [file.name], allocatedBytes: file.bytes,
        lastModified: file.modified, lastAccessed: file.accessed
      )
    }
  }
}
