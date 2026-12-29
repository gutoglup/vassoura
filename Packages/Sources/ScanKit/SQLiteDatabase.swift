import Foundation
import SQLite3

struct SQLiteError: Error, Equatable, CustomNSError {
  let code: Int32

  /// What the log shows.
  var errorCode: Int { Int(code) }

  var isDamagedFile: Bool {
    code == SQLITE_NOTADB || code == SQLITE_CORRUPT
  }
}

enum SQLiteValue {
  case integer(Int64)
  case real(Double)
  case text(String)
  case null

  static func date(_ date: Date?) -> Self {
    date.map { .real($0.timeIntervalSinceReferenceDate) } ?? .null
  }
}

/// A thin wrapper over the system SQLite, just enough for the scan index.
/// Closing on deinit also rolls back a transaction that was not committed.
final class SQLiteDatabase {
  /// How long to wait for another connection to let go of the file. The app and
  /// the scheduled cleanup are two processes that may open it at once.
  private static let busyTimeoutMilliseconds: Int32 = 10_000

  private var handle: OpaquePointer?

  init(path: String) throws {
    let code = sqlite3_open(path, &handle)
    guard code == SQLITE_OK else {
      sqlite3_close(handle)
      throw SQLiteError(code: code)
    }
    // Without it, a locked file fails at once with SQLITE_BUSY.
    sqlite3_busy_timeout(handle, Self.busyTimeoutMilliseconds)
  }

  deinit {
    sqlite3_close_v2(handle)
  }

  func execute(_ sql: String) throws {
    let code = sqlite3_exec(handle, sql, nil, nil, nil)
    guard code == SQLITE_OK else { throw SQLiteError(code: code) }
  }

  func prepare(_ sql: String) throws -> SQLiteStatement {
    var statement: OpaquePointer?
    let code = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
    guard code == SQLITE_OK, let statement else { throw SQLiteError(code: code) }
    return SQLiteStatement(statement)
  }

  func run(_ sql: String, _ values: [SQLiteValue]) throws {
    try prepare(sql).run(values)
  }

  func rows<T>(
    _ sql: String, _ values: [SQLiteValue] = [], _ transform: (SQLiteStatement) -> T
  ) throws -> [T] {
    let statement = try prepare(sql)
    try statement.bind(values)
    var result: [T] = []
    while try statement.step() { result.append(transform(statement)) }
    return result
  }

  func integer(_ sql: String) throws -> Int32 {
    try rows(sql) { Int32(truncatingIfNeeded: $0.integer(0)) }.first ?? 0
  }
}

final class SQLiteStatement {
  private let statement: OpaquePointer

  init(_ statement: OpaquePointer) {
    self.statement = statement
  }

  deinit {
    sqlite3_finalize(statement)
  }

  func run(_ values: [SQLiteValue]) throws {
    try bind(values)
    _ = try step()
  }

  func bind(_ values: [SQLiteValue]) throws {
    sqlite3_reset(statement)
    // Tells SQLite to copy the string before the call returns.
    let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    for (offset, value) in values.enumerated() {
      let index = Int32(offset + 1)
      let code = switch value {
      case .integer(let number): sqlite3_bind_int64(statement, index, number)
      case .real(let number): sqlite3_bind_double(statement, index, number)
      case .text(let string): sqlite3_bind_text(statement, index, string, -1, transient)
      case .null: sqlite3_bind_null(statement, index)
      }
      guard code == SQLITE_OK else { throw SQLiteError(code: code) }
    }
  }

  /// True while there is a row to read.
  func step() throws -> Bool {
    switch sqlite3_step(statement) {
    case SQLITE_ROW: true
    case SQLITE_DONE: false
    case let code: throw SQLiteError(code: code)
    }
  }

  func integer(_ column: Int32) -> Int64 {
    sqlite3_column_int64(statement, column)
  }

  func text(_ column: Int32) -> String {
    sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
  }

  func isNull(_ column: Int32) -> Bool {
    sqlite3_column_type(statement, column) == SQLITE_NULL
  }

  func date(_ column: Int32) -> Date? {
    guard !isNull(column) else { return nil }
    return Date(timeIntervalSinceReferenceDate: sqlite3_column_double(statement, column))
  }
}
