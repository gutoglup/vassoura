import CryptoKit
import Foundation
import LogKit

/// Remembers answers, so the same folder is not sent twice.
///
/// Errors are not remembered: a folder that got no answer is asked about again.
public actor ClassificationCache {
  private let file: URL?
  private var answers: [String: Classification]
  private var pending: [String: Task<Classification, any Error>] = [:]

  /// Without a `file`, answers last as long as the cache does.
  public init(file: URL? = nil) {
    self.file = file
    // A missing or damaged file only means asking again.
    answers = file.flatMap { try? JSONDecoder().decode([String: Classification].self, from: Data(contentsOf: $0)) }
      ?? [:]
  }

  public static var defaultFile: URL {
    URL.applicationSupportDirectory.appending(path: "Vassoura/ai-cache.json")
  }

  func answer(
    for signature: String, ask: @escaping @Sendable () async throws -> Classification
  ) async throws -> Classification {
    if let answer = answers[signature] { return answer }
    if let task = pending[signature] { return try await task.value }
    let task = Task { try await ask() }
    pending[signature] = task
    defer { pending[signature] = nil }
    let answer = try await task.value
    answers[signature] = answer
    save()
    return answer
  }

  /// Readable only by the person. A failure to write costs a repeated question.
  private func save() {
    guard let file, let data = try? JSONEncoder().encode(answers) else { return }
    let manager = FileManager.default
    try? manager.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    do {
      try data.write(to: file, options: .atomic)
    } catch {
      ModuleLog.classifier.failure("The answers couldn't be saved", error)
      return
    }
    try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
  }
}

extension FolderCard {
  /// What makes a folder the same one: its path and the names inside it.
  /// Sizes, counts and dates change all the time and are left out.
  var signature: String {
    let parts = [[path], largestSubfolders.sorted(), commonExtensions.sorted()]
    let data = (try? JSONEncoder().encode(parts)) ?? Data(path.utf8)
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}

/// Asks `provider` only about what the cache has not seen.
public struct CachedProvider: AIProvider {
  private let provider: any AIProvider
  private let name: String
  private let cache: ClassificationCache

  /// `name` tells providers apart, so it includes whatever changes the answers,
  /// such as the model and the server address.
  public init(_ provider: any AIProvider, name: String, cache: ClassificationCache) {
    self.provider = provider
    self.name = name
    self.cache = cache
  }

  public func classify(_ card: FolderCard) async throws -> Classification {
    try await cache.answer(for: "\(name)\n\(card.signature)") { [provider] in
      try await provider.classify(card)
    }
  }
}
