import Foundation
import LogKit

/// One line of the history.
public struct CleanRecord: Codable, Equatable, Sendable {
  public enum Result: String, Codable, Sendable {
    case movedToTrash
    case officialCommand
    case deletedPermanently
    case notCleaned
    /// The item was moved back from the Trash by Put Back.
    case putBack
  }

  public var date: Date
  public var path: String
  public var result: Result
  public var freedBytes: Int64
  public var trashedBytes: Int64
  /// Why it was not cleaned.
  public var note: String?
  /// Set when the app moved the item to the Trash. Older lines have none.
  public var trashed: TrashedItem?

  public init(
    date: Date, path: String, result: Result, freedBytes: Int64 = 0, trashedBytes: Int64 = 0,
    note: String? = nil, trashed: TrashedItem? = nil
  ) {
    self.date = date
    self.path = path
    self.result = result
    self.freedBytes = freedBytes
    self.trashedBytes = trashedBytes
    self.note = note
    self.trashed = trashed
  }
}

/// What was cleaned, when and how much was freed: one JSON object per line,
/// in a file only the person can read.
struct CleanHistory: Sendable {
  let file: URL

  static var defaultFile: URL {
    URL.applicationSupportDirectory.appending(path: "Vassoura/history.jsonl")
  }

  /// Fails if a line could not be written later.
  func prepare() throws {
    let manager = FileManager.default
    try manager.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    let path = file.path(percentEncoded: false)
    if !manager.fileExists(atPath: path) {
      guard manager.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
        throw CocoaError(.fileWriteNoPermission)
      }
    }
    try FileHandle(forWritingTo: file).close()
  }

  func append(_ record: CleanRecord) throws {
    let handle = try FileHandle(forWritingTo: file)
    defer { try? handle.close() }
    try handle.seekToEnd()
    var line = try JSONEncoder().encode(record)
    line.append(UInt8(ascii: "\n"))
    try handle.write(contentsOf: line)
  }

  /// Newest first. A damaged line is skipped, not the whole history.
  func records() throws -> [CleanRecord] {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return [] }
    let decoder = JSONDecoder()
    let lines = try Data(contentsOf: file).split(separator: UInt8(ascii: "\n"))
    let records = lines.compactMap { try? decoder.decode(CleanRecord.self, from: $0) }
    if records.count < lines.count {
      ModuleLog.cleanup.failure("Damaged lines of the cleanup history were skipped")
    }
    return records.reversed()
  }
}
