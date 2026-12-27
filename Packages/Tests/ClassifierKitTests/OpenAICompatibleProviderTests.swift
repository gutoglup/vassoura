import Foundation
import SecretsKit
import Synchronization
import Testing

@testable import ClassifierKit

private let secret = "sk-test-not-a-real-key"

private func card() -> FolderCard {
  FolderCard(
    folder: URL(filePath: "/Users/someone/Library/Caches/tool"), home: URL(filePath: "/Users/someone"),
    fileCount: 1, sizeInBytes: 1
  )
}

private func server(_ address: String = "http://localhost:11434/v1") throws -> OpenAIServer {
  try #require(OpenAIServer(address: address, model: "a-model"))
}

private func completion(_ content: String) throws -> Data {
  try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
}

private func json(kind: String = "cache", owner: String = "Tool") -> String {
  #"{"owner":"\#(owner)","kind":"\#(kind)","safeToDelete":true,"confidence":0.5,"explanation":"A cache."}"#
}

private final class Sent: Sendable {
  private let requests = Mutex<[URLRequest]>([])
  var all: [URLRequest] { requests.withLock { $0 } }
  func add(_ request: URLRequest) { requests.withLock { $0.append(request) } }
}

private func provider(
  _ server: OpenAIServer, key: String? = nil, status: Int = 200, body: Data, sent: Sent = Sent()
) -> OpenAICompatibleProvider {
  OpenAICompatibleProvider(server: server, key: key.flatMap(APIKey.init)) { request in
    sent.add(request)
    let url = try #require(request.url)
    let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
    return (body, response)
  }
}

@Suite struct OpenAICompatibleProviderTests {
  @Test func asksForStructuredOutputWithoutAKey() async throws {
    let sent = Sent()
    let result = try await provider(try server(), body: try completion(json()), sent: sent).classify(card())
    let expected = Classification(
      owner: "Tool", kind: .cache, isSafeToDelete: true, confidence: 0.5, explanation: "A cache."
    )
    #expect(result == expected)

    let request = try #require(sent.all.first)
    #expect(request.url?.absoluteString == "http://localhost:11434/v1/chat/completions")
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    #expect(request.timeoutInterval == OpenAIServer.defaultTimeout)
    let body = String(bytes: try #require(request.httpBody), encoding: .utf8) ?? ""
    #expect(body.contains(#""model":"a-model""#))
    #expect(body.contains(#""type":"json_schema""#))
    #expect(body.contains("~/Library/Caches/tool"))
    #expect(!body.contains("someone"))
  }

  @Test func sendsTheKeyOnlyInTheHeader() async throws {
    let sent = Sent()
    _ = try await provider(
      try server("https://api.openai.com/v1/"), key: secret, body: try completion(json()), sent: sent
    ).classify(card())
    let request = try #require(sent.all.first)
    #expect(request.url?.absoluteString == "https://api.openai.com/v1/chat/completions")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(secret)")
    #expect(!(String(bytes: request.httpBody ?? Data(), encoding: .utf8) ?? "").contains(secret))
  }

  @Test func neverSendsAKeyUnencryptedToAnotherComputer() async throws {
    let sent = Sent()
    let remote = provider(try server("http://192.168.0.10:1234/v1"), key: secret, body: Data(), sent: sent)
    await #expect(throws: ClassifierError.insecureAddress) { try await remote.classify(card()) }
    await #expect(throws: ClassifierError.insecureAddress) { try await remote.test() }
    #expect(sent.all.isEmpty)
  }

  @Test(arguments: ["userData", "model", "unknown", "nonsense"])
  func neverCallsSafeWhatDoesNotComeBack(kind: String) async throws {
    let result = try await provider(try server(), body: try completion(json(kind: kind))).classify(card())
    #expect(!result.isSafeToDelete)
  }

  @Test func readsJSONInACodeBlockAndAnUnknownOwner() async throws {
    let content = "```json\n\(json(owner: "Unknown"))\n```"
    let result = try await provider(try server(), body: try completion(content)).classify(card())
    #expect(result.owner == nil)
    #expect(result.kind == .cache)
  }

  @Test(arguments: ["I can't help with that.", "{\"owner\":\"Tool\"", "{}", "} {"])
  func anythingElseIsNoAnswer(content: String) async throws {
    let provider = provider(try server(), body: try completion(content))
    await #expect(throws: ClassifierError.noAnswer) { try await provider.classify(card()) }
  }

  @Test(arguments: [
    (401, KeyTestFailure.refusedKey),
    (404, KeyTestFailure.unexpectedAnswer(status: 404)),
    (302, KeyTestFailure.unexpectedAnswer(status: 302)),
  ])
  func explainsAnErrorWithoutRepeatingTheAnswer(status: Int, failure: KeyTestFailure) async throws {
    let echo = Data("Incorrect key: \(secret)".utf8)
    let provider = provider(try server(), key: secret, status: status, body: echo)
    await #expect(throws: failure) { try await provider.classify(card()) }
    await #expect(throws: failure) { try await provider.test() }
    #expect(!failure.localizedDescription.contains(secret))
  }

  @Test func aServerThatDoesNotAnswerIsUnreachable() async throws {
    let provider = OpenAICompatibleProvider(server: try server(), key: nil) { _ in throw URLError(.timedOut) }
    await #expect(throws: KeyTestFailure.unreachable) { try await provider.classify(card()) }
  }

  @Test func testingSendsNothingAboutAFolder() async throws {
    let sent = Sent()
    try await provider(try server(), body: Data(), sent: sent).test()
    #expect(sent.all.map { $0.url?.path() } == ["/v1/models"])
    #expect(sent.all.first?.httpBody == nil)
  }

  @Test func testingRefusesAModelTheServerDoesNotHave() async throws {
    let list = Data(#"{"data":[{"id":"other"},{"id":"a-model:latest"}]}"#.utf8)
    try await provider(try server(), body: list).test()
    let missing = Data(#"{"data":[{"id":"other"}]}"#.utf8)
    await #expect(throws: KeyTestFailure.unknownModel) { try await provider(try server(), body: missing).test() }
  }

  @Test func testingOpenRouterChecksTheKey() async throws {
    let sent = Sent()
    let server = try server("https://openrouter.ai/api/v1")
    try await provider(server, key: secret, body: Data(), sent: sent).test()
    #expect(sent.all.map { $0.url?.path() } == ["/api/v1/key", "/api/v1/models"])
    await #expect(throws: ClassifierError.missingKey) { try await provider(server, body: Data()).test() }
  }

  @Test(arguments: [
    "http://localhost:11434/v1", "http://127.0.0.1:1234/v1", "http://127.8.8.8/v1", "http://[::1]:1234/v1",
    "http://LOCALHOST/v1",
  ])
  func knowsAnAddressOnThisMac(address: String) throws {
    #expect(try server(address).destination == .thisMac)
  }

  @Test(arguments: [
    "https://api.openai.com/v1", "http://192.168.0.10/v1", "http://studio.local:1234/v1",
    "http://127.example.com/v1", "http://localhost.example.com/v1", "http://0.0.0.0/v1",
  ])
  func knowsAnAddressThatLeavesThisMac(address: String) throws {
    #expect(try server(address).destination == .otherComputer)
  }

  @Test(arguments: ["", "localhost:11434", "ftp://host/v1", "http://", "https://user:pass@host/v1", "http://h/v1?key=1"])
  func rejectsWhatIsNotAPlainWebAddress(address: String) {
    #expect(OpenAIServer(address: address, model: "a-model") == nil)
  }

  @Test func needsAModel() {
    #expect(OpenAIServer(address: "http://localhost/v1", model: "  ") == nil)
  }

  @Test func stopsAtTheRequestLimit() async throws {
    let sent = Sent()
    let inner = provider(try server(), body: try completion(json()), sent: sent)
    let limited = LimitedProvider(inner, limit: 2)
    _ = try await limited.classify(card())
    _ = try await limited.classify(card())
    await #expect(throws: ClassifierError.requestLimitReached) { try await limited.classify(card()) }
    #expect(sent.all.count == 2)
  }

  @Test func rememberedAnswersDoNotCount() async throws {
    let limited = LimitedProvider(provider(try server(), body: try completion(json())), limit: 1)
    let cached = CachedProvider(limited, name: try server().cacheName, cache: ClassificationCache())
    _ = try await cached.classify(card())
    _ = try await cached.classify(card())
  }
}

/// Talks to a real server, so it only runs on request:
/// `VASSOURA_SERVER=http://localhost:11434/v1 VASSOURA_SERVER_MODEL=name \
/// swift test --package-path Packages --filter RealOpenAIServer`
@Suite struct RealOpenAIServerTests {
  private static let address = ProcessInfo.processInfo.environment["VASSOURA_SERVER"]

  @Test(.enabled(if: address != nil))
  func answersAboutTheLabeledSet() async throws {
    let model = ProcessInfo.processInfo.environment["VASSOURA_SERVER_MODEL"] ?? ""
    let server = try #require(OpenAIServer(address: Self.address ?? "", model: model))
    let provider = OpenAICompatibleProvider(server: server)
    try await provider.test()
    let result = await Accuracy.measure(provider, on: try LabeledFolder.all())
    print("\(server.cacheName): \(result)")
    #expect(result.folders > 0)
  }
}
