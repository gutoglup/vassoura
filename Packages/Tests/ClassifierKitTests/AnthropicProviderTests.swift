import Dependencies
import Foundation
import SecretsKit
import Synchronization
import Testing

@testable import ClassifierKit

private let secret = "sk-ant-test-not-a-real-key"

private func card() -> FolderCard {
  FolderCard(
    folder: URL(filePath: "/Users/someone/Library/Caches/tool"), home: URL(filePath: "/Users/someone"),
    fileCount: 1, sizeInBytes: 1
  )
}

private func json(kind: String = "cache") -> String {
  #"{"owner":"Tool","kind":"\#(kind)","safeToDelete":true,"confidence":0.5,"explanation":"A cache."}"#
}

private func reply(_ text: String, stopReason: String = "end_turn") throws -> Data {
  try JSONSerialization.data(withJSONObject: [
    "stop_reason": stopReason,
    "content": [["type": "thinking", "thinking": ""], ["type": "text", "text": text]],
  ])
}

private final class Sent: Sendable {
  private let requests = Mutex<[URLRequest]>([])
  var all: [URLRequest] { requests.withLock { $0 } }
  func add(_ request: URLRequest) { requests.withLock { $0.append(request) } }
}

private func provider(
  model: String = AnthropicProvider.defaultModel, status: Int = 200, body: Data, sent: Sent = Sent()
) throws -> AnthropicProvider {
  let key = try #require(APIKey(secret))
  let provider = AnthropicProvider(key: key, model: model) { request in
    sent.add(request)
    let url = try #require(request.url)
    let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
    return (body, response)
  }
  return try #require(provider)
}

private func object(_ request: URLRequest) throws -> [String: Any] {
  let data = try #require(request.httpBody)
  return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@Suite struct AnthropicProviderTests {
  @Test func asksForStructuredOutputWithTheKeyInItsHeader() async throws {
    let sent = Sent()
    let result = try await provider(body: try reply(json()), sent: sent).classify(card())
    let expected = Classification(
      owner: "Tool", kind: .cache, isSafeToDelete: true, confidence: 0.5, explanation: "A cache."
    )
    #expect(result == expected)

    let request = try #require(sent.all.first)
    #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
    #expect(request.value(forHTTPHeaderField: "x-api-key") == secret)
    #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
    #expect(request.value(forHTTPHeaderField: "anthropic-beta") == "server-side-fallback-2026-07-01")

    let body = try object(request)
    #expect(body["model"] as? String == "claude-opus-5-6")
    #expect(body["fallbacks"] as? String == "default")
    let config = try #require(body["output_config"] as? [String: Any])
    #expect(config["effort"] as? String == "low")
    #expect((config["format"] as? [String: Any])?["type"] as? String == "json_schema")

    let text = String(bytes: try #require(request.httpBody), encoding: .utf8) ?? ""
    #expect(text.contains("~/Library/Caches/tool"))
    #expect(!text.contains("someone"))
    #expect(!text.contains(secret))
  }

  @Test func anotherModelGetsNothingItMightRefuse() async throws {
    let sent = Sent()
    _ = try await provider(model: "claude-haiku-4-5", body: try reply(json()), sent: sent).classify(card())
    let request = try #require(sent.all.first)
    let body = try object(request)
    #expect(body["fallbacks"] == nil)
    #expect((body["output_config"] as? [String: Any])?["effort"] == nil)
    #expect(request.value(forHTTPHeaderField: "anthropic-beta") == nil)
  }

  @Test(arguments: ["refusal", "max_tokens", "schema_enforcement_failed"])
  func anUnfinishedAnswerIsNotRead(stopReason: String) async throws {
    let provider = try provider(body: try reply(json(), stopReason: stopReason))
    await #expect(throws: ClassifierError.noAnswer) { try await provider.classify(card()) }
  }

  @Test(arguments: ["userData", "model", "unknown", "nonsense"])
  func neverCallsSafeWhatDoesNotComeBack(kind: String) async throws {
    let result = try await provider(body: try reply(json(kind: kind))).classify(card())
    #expect(!result.isSafeToDelete)
  }

  @Test(arguments: [
    (401, KeyTestFailure.refusedKey),
    (529, KeyTestFailure.unexpectedAnswer(status: 529)),
  ])
  func explainsAnErrorWithoutRepeatingTheAnswer(status: Int, failure: KeyTestFailure) async throws {
    let provider = try provider(status: status, body: Data("bad key: \(secret)".utf8))
    await #expect(throws: failure) { try await provider.classify(card()) }
    await #expect(throws: failure) { try await provider.test() }
    #expect(!failure.localizedDescription.contains(secret))
  }

  @Test func testingAModelThatDoesNotExistSaysSo() async throws {
    let provider = try provider(status: 404, body: Data())
    await #expect(throws: KeyTestFailure.unknownModel) { try await provider.test() }
  }

  @Test func testingSendsNothingAboutAFolder() async throws {
    let sent = Sent()
    try await provider(body: Data(), sent: sent).test()
    #expect(sent.all.map { $0.url?.absoluteString } == ["https://api.anthropic.com/v1/models/claude-opus-5-6"])
    #expect(sent.all.first?.httpBody == nil)
  }

  @Test func takesTheAnthropicKeyFromTheKeychain() throws {
    let asked = Mutex<[KeyedProvider]>([])
    try withDependencies {
      $0.secrets.read = { provider in
        asked.withLock { $0.append(provider) }
        return APIKey(secret)
      }
    } operation: {
      let provider = try AnthropicProvider.withSavedKey()
      #expect(provider != nil)
    }
    #expect(asked.withLock { $0 } == [.anthropic])
  }

  @Test func offersNothingWithoutASavedKey() throws {
    try withDependencies {
      $0.secrets.read = { _ in nil }
    } operation: {
      let provider = try AnthropicProvider.withSavedKey()
      #expect(provider == nil)
    }
  }

  @Test func needsAModel() throws {
    let key = try #require(APIKey(secret))
    #expect(AnthropicProvider(key: key, model: " ") == nil)
  }
}
