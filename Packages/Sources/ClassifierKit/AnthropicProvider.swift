import Dependencies
import Foundation
import SecretsKit

/// Claude, with the person's own key. The card leaves this Mac.
///
/// Swift has no official Anthropic SDK, so this calls the Messages API directly.
public struct AnthropicProvider: AIProvider {
  public static let defaultModel = "claude-opus-5-6"

  private static let api = URL(string: "https://api.anthropic.com/v1")!
  /// Room for the thinking that comes before the answer.
  private static let maxTokens = 4096

  private let model: String
  private let key: APIKey
  private let timeout: TimeInterval
  private let send: HTTP.Transport
  private let language: String

  /// `nil` without a model.
  public init?(key: APIKey, model: String = defaultModel, timeout: TimeInterval = 120) {
    self.init(key: key, model: model, timeout: timeout, send: HTTP.transport(timeout: timeout))
  }

  init?(
    key: APIKey, model: String, timeout: TimeInterval = 120, language: String = AnswerLanguage.current,
    send: @escaping HTTP.Transport
  ) {
    let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !model.isEmpty else { return nil }
    self.model = model
    self.key = key
    self.timeout = timeout
    self.send = send
    self.language = language
  }

  /// With the key saved in the Keychain. `nil` when none is saved.
  public static func withSavedKey(model: String = defaultModel) throws -> Self? {
    @Dependency(\.secrets) var secrets
    return try secrets.read(.anthropic).flatMap { Self(key: $0, model: model) }
  }

  /// Tells cached answers apart.
  public var cacheName: String { "anthropic/\(model)" }

  public func classify(_ card: FolderCard) async throws -> Classification {
    var request = request(Self.api.appending(path: "messages"))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")

    var outputConfig: [String: Any] = ["format": ["type": "json_schema", "schema": ModelPrompt.schema]]
    var body: [String: Any] = [
      "model": model,
      "max_tokens": Self.maxTokens,
      "system": ModelPrompt.instructions(in: language),
      "messages": [["role": "user", "content": try ModelPrompt.message(for: card)]],
    ]
    // Another model may not accept these, so only the default gets them.
    if model == Self.defaultModel {
      outputConfig["effort"] = "low"
      // A declined request is answered by the model the API recommends.
      body["fallbacks"] = "default"
      request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
    }
    body["output_config"] = outputConfig
    request.httpBody = try JSONSerialization.data(
      withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes]
    )
    return try Self.classification(from: try await HTTP.answer(to: request, send: send))
  }

  /// The "Test" button. It asks about the model, which checks the key and the
  /// name, sends nothing about any folder and costs nothing.
  public func test() async throws {
    do {
      _ = try await HTTP.answer(to: request(Self.api.appending(path: "models").appending(component: model)), send: send)
    } catch KeyTestFailure.unexpectedAnswer(status: 404) {
      throw KeyTestFailure.unknownModel
    }
  }

  private func request(_ url: URL) -> URLRequest {
    var request = URLRequest(url: url)
    request.timeoutInterval = timeout
    request.setValue(key.reveal(), forHTTPHeaderField: "x-api-key")
    request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
    return request
  }

  /// Only a finished answer is read: a refusal, a cut-off one or one that broke
  /// the schema is `noAnswer`.
  private static func classification(from data: Data) throws -> Classification {
    guard
      let message = try? JSONDecoder().decode(Reply.self, from: data),
      message.stopReason == "end_turn",
      // Thinking comes first, and a fallback leaves a block of its own.
      let text = message.content.last(where: { $0.type == "text" })?.text
    else { throw ClassifierError.noAnswer }
    return try ModelPrompt.classification(from: text)
  }
}

/// The parts of a message that are read.
private struct Reply: Decodable {
  let content: [Block]
  let stopReason: String?

  private enum CodingKeys: String, CodingKey {
    case content
    case stopReason = "stop_reason"
  }
}

private struct Block: Decodable {
  let type: String
  let text: String?
}
