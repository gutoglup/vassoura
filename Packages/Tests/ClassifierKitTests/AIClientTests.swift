import Dependencies
import Foundation
import SecretsKit
import Synchronization
import Testing

@testable import ClassifierKit

private let answer = Classification(
  owner: "Tool", kind: .cache, isSafeToDelete: true, confidence: 0.5, explanation: "A cache."
)

private func card() -> FolderCard {
  FolderCard(
    folder: URL(filePath: "/Users/someone/Library/Caches/tool"), home: URL(filePath: "/Users/someone"),
    fileCount: 1, sizeInBytes: 1
  )
}

private func remote() -> AISettings {
  var settings = AISettings()
  settings.provider = .openAICompatible
  settings.address = "https://api.example.com/v1"
  settings.model = "a-model"
  return settings
}

private struct Stub: AIProvider {
  var check: @Sendable () async throws -> Classification
  func classify(_ card: FolderCard) async throws -> Classification { try await check() }
}

private func temporaryFile() -> URL {
  URL.temporaryDirectory.appending(path: "vassoura-\(UUID().uuidString)/ai-sent.json")
}

private func client(_ log: SentLog, _ provider: Stub) -> AIClient {
  AIClient.live(log: log, defaults: { .standard }, provider: { _ in provider })
}

private func run<T>(_ body: () async throws -> T) async rethrows -> T {
  try await withDependencies {
    $0.date = .constant(Date(timeIntervalSince1970: 0))
    $0.uuid = .incrementing
  } operation: {
    try await body()
  }
}

@Suite struct AIClientTests {
  @Test func logsTheRequestBeforeSendingItAndThenTheAnswer() async throws {
    let file = temporaryFile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let log = SentLog(file: file)
    let aiClient = client(log, Stub {
      let logged = await log.records()
      #expect(logged.count == 1)
      #expect(logged.first?.answer == nil)
      return answer
    })
    try await run {
      let record = try await aiClient.ask(card(), remote())
      #expect(record.answer == answer)
      #expect(record.message == (try aiClient.message(card(), remote())))
      #expect(record.message.contains("~/Library/Caches/tool"))
      #expect(!record.message.contains("someone"))
      #expect(await aiClient.records() == [record])
      #expect(await aiClient.answered(card(), remote()) == record)
      var other = remote()
      other.model = "another"
      #expect(await aiClient.answered(card(), other) == nil)
      #expect(await aiClient.lastAnswer(card().path, remote()) == record)
      #expect(await aiClient.lastAnswer(card().path, other) == nil)
      #expect(await aiClient.lastAnswer("~/elsewhere", remote()) == nil)
    }
    let attributes = try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
    #expect(attributes[.posixPermissions] as? Int == 0o600)
  }

  @Test func keepsARequestThatFailed() async throws {
    let file = temporaryFile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let aiClient = client(SentLog(file: file), Stub { throw KeyTestFailure.unreachable })
    let record = try await run { try await aiClient.ask(card(), remote()) }
    #expect(record.failure == KeyTestFailure.unreachable.localizedDescription)
    #expect(await aiClient.records().count == 1)
  }

  @Test func sendsNothingItCannotLog() async throws {
    let file = temporaryFile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("damaged".utf8).write(to: file)
    let aiClient = client(SentLog(file: file), Stub {
      Issue.record("Sent without a log")
      return answer
    })
    await #expect(throws: (any Error).self) { try await run { try await aiClient.ask(card(), remote()) } }
    #expect(try String(contentsOf: file, encoding: .utf8) == "damaged")
  }

  @Test func asksBeforeSendingToAnotherComputer() {
    var settings = remote()
    #expect(settings.needsApproval)
    settings.approvedAddress = "https://api.example.com/v1"
    #expect(!settings.needsApproval)
    settings.address = "https://other.example.com/v1"
    #expect(settings.needsApproval)
    settings.address = "http://localhost:1234/v1"
    #expect(!settings.needsApproval)
  }

  @Test func asksBeforeSendingToAnthropicWithTheSameMessageItLogs() throws {
    var settings = AISettings()
    settings.provider = .anthropic
    #expect(settings.needsApproval)
    settings.approvedAddress = settings.approvalAddress
    #expect(!settings.needsApproval)
    #expect(settings.destination == "api.anthropic.com")
    let aiClient = client(SentLog(file: temporaryFile()), Stub { answer })
    let expected = ModelPrompt.instructions() + "\n\n" + (try ModelPrompt.message(for: card()))
    #expect(try aiClient.message(card(), settings) == expected)
  }

  @Test func readsSettingsSavedBeforeAnthropic() throws {
    let saved = #"{"provider":"openAICompatible","address":"http://localhost:1/v1","model":"m","requestsPerScan":7}"#
    let settings = try JSONDecoder().decode(AISettings.self, from: Data(saved.utf8))
    #expect(settings.requestsPerScan == 7)
    #expect(settings.claudeModel == AnthropicProvider.defaultModel)
  }

  @Test(arguments: [
    ("https://api.example.com/v1/other", true), ("https://api.example.com:8443/v1", false),
    ("http://api.example.com/v1", false), ("https://api.example.com.evil.test/v1", false),
  ])
  func aKeyGoesOnlyToTheServerItWasTypedFor(address: String, expected: Bool) {
    var settings = remote()
    settings.keyAddress = "https://api.example.com/v1"
    settings.address = address
    #expect(settings.isKeyForThisAddress == expected)
  }

  @Test func countsFilesAndExtensionsByNameOnly() throws {
    let folder = URL.temporaryDirectory.appending(path: "vassoura-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder.appending(path: "inner"), withIntermediateDirectories: true)
    for name in ["a.JPG", "b.jpg", "inner/c.db", "README"] {
      try Data().write(to: folder.appending(path: name))
    }
    let contents = FolderContents(of: folder)
    #expect(contents == FolderContents(fileCount: 4, commonExtensions: ["jpg", "db"]))
  }
}

@Suite struct FolderContentsTests {
  @Test func doesNotLookInsideMediaLibraries() async throws {
    let root = URL.temporaryDirectory.appending(path: "vassoura-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    for path in ["Music/Music/a.m4a", "Music/Old.musiclibrary/b.db", "Music/stem.wav"] {
      let file = root.appending(path: path)
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data([1]).write(to: file)
    }
    let contents = await AIClient.liveValue.contents(root.appending(path: "Music", directoryHint: .isDirectory))
    #expect(contents == FolderContents(fileCount: 1, commonExtensions: ["wav"]))
  }
}
