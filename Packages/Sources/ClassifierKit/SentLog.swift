import Foundation
import LogKit

/// One request: what was sent, where, and what came back.
public struct SentRecord: Codable, Equatable, Identifiable, Sendable {
  public let id: UUID
  public let date: Date
  /// The folder as the card names it, with `~`.
  public let folder: String
  public let provider: AISettings.Provider
  public let destination: String
  /// Everything that was sent, word for word.
  public let message: String
  public var answer: Classification?
  public var failure: String?
  /// Tells whether a later question would be the same one.
  var question: String

  public init(
    id: UUID, date: Date, folder: String, provider: AISettings.Provider, destination: String, message: String,
    answer: Classification? = nil, failure: String? = nil, question: String = ""
  ) {
    self.id = id
    self.date = date
    self.folder = folder
    self.provider = provider
    self.destination = destination
    self.message = message
    self.answer = answer
    self.failure = failure
    self.question = question
  }
}

/// Every request, kept in a file only the person can read.
actor SentLog {
  private let file: URL

  init(file: URL = URL.applicationSupportDirectory.appending(path: "Vassoura/ai-sent.json")) {
    self.file = file
  }

  /// Oldest first.
  func records() -> [SentRecord] {
    do {
      return try JSONDecoder().decode([SentRecord].self, from: Data(contentsOf: file))
    } catch {
      ModuleLog.classifier.readFailure("The log of what was sent couldn't be read", error)
      return []
    }
  }

  /// Adds the record, or replaces the one with its id.
  func keep(_ record: SentRecord) throws {
    let manager = FileManager.default
    var all: [SentRecord] = []
    if manager.fileExists(atPath: file.path(percentEncoded: false)) {
      // A damaged log is not written over: the throw stops the request.
      all = try JSONDecoder().decode([SentRecord].self, from: Data(contentsOf: file))
    }
    if let index = all.firstIndex(where: { $0.id == record.id }) {
      all[index] = record
    } else {
      all.append(record)
    }
    try manager.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    try JSONEncoder().encode(all).write(to: file, options: .atomic)
    try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
  }
}
