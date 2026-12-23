import Foundation
import Synchronization
import Testing

@testable import ClassifierKit

private let answer = Classification(
  owner: "Tool", kind: .cache, isSafeToDelete: true, confidence: 0.5, explanation: "A cache."
)

/// Counts the questions that reach it.
private final class CountingProvider: AIProvider {
  private let count = Mutex(0)
  private let failures: Int

  init(failures: Int = 0) {
    self.failures = failures
  }

  var asked: Int { count.withLock { $0 } }

  func classify(_ card: FolderCard) async throws -> Classification {
    let number = count.withLock {
      $0 += 1
      return $0
    }
    await Task.yield()
    if number <= failures { throw ClassifierError.noRecordedAnswer }
    return answer
  }
}

private func card(
  _ path: String = "/Users/someone/tool", subfolders: [String] = ["a", "b"], size: Int64 = 1
) -> FolderCard {
  FolderCard(
    folder: URL(filePath: path), home: URL(filePath: "/Users/someone"), largestSubfolders: subfolders,
    fileCount: Int(size), sizeInBytes: size
  )
}

@Suite struct ClassificationCacheTests {
  @Test func doesNotAskTwiceAboutTheSameFolder() async throws {
    let provider = CountingProvider()
    let cached = CachedProvider(provider, name: "one", cache: ClassificationCache())
    _ = try await cached.classify(card())
    // Grown, and with another subfolder now the largest.
    let second = try await cached.classify(card(subfolders: ["b", "a"], size: 900))
    #expect(second == answer)
    #expect(provider.asked == 1)
  }

  @Test func asksAgainWhenTheFolderOrTheProviderChanges() async throws {
    let provider = CountingProvider()
    let cache = ClassificationCache()
    let cached = CachedProvider(provider, name: "one", cache: cache)
    _ = try await cached.classify(card())
    _ = try await cached.classify(card("/Users/someone/other"))
    _ = try await cached.classify(card(subfolders: ["a", "c"]))
    _ = try await CachedProvider(provider, name: "two", cache: cache).classify(card())
    #expect(provider.asked == 4)
  }

  @Test func sendsOneQuestionForSimultaneousRequests() async throws {
    let provider = CountingProvider()
    let cached = CachedProvider(provider, name: "one", cache: ClassificationCache())
    async let first = cached.classify(card())
    async let second = cached.classify(card())
    _ = try await (first, second)
    #expect(provider.asked == 1)
  }

  @Test func doesNotRememberAFailure() async throws {
    let provider = CountingProvider(failures: 1)
    let cached = CachedProvider(provider, name: "one", cache: ClassificationCache())
    await #expect(throws: ClassifierError.noRecordedAnswer) { try await cached.classify(card()) }
    #expect(try await cached.classify(card()) == answer)
  }

  @Test func remembersAcrossLaunchesInAPrivateFile() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "ai-cache.json")
    let provider = CountingProvider()
    for _ in 0..<2 {
      let cached = CachedProvider(provider, name: "one", cache: ClassificationCache(file: file))
      #expect(try await cached.classify(card()) == answer)
    }
    #expect(provider.asked == 1)
    let mode = try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.posixPermissions]
    #expect(mode as? Int == 0o600)
    let text = try String(contentsOf: file, encoding: .utf8)
    #expect(!text.contains("someone"))
  }

  @Test func startsEmptyFromADamagedFile() async throws {
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    try Data("not json".utf8).write(to: file)
    let provider = CountingProvider()
    let cached = CachedProvider(provider, name: "one", cache: ClassificationCache(file: file))
    _ = try await cached.classify(card())
    #expect(provider.asked == 1)
  }
}
