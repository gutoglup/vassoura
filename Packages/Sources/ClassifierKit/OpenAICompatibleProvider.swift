import Foundation
import SecretsKit

/// A server that speaks the OpenAI chat API.
///
/// Failures are `KeyTestFailure`, which carries no text from the request or the
/// answer, so neither the key nor the card can end up in a message or a log.
public struct OpenAICompatibleProvider: AIProvider {
  private let server: OpenAIServer
  private let key: APIKey?
  private let send: HTTP.Transport
  private let language: String

  /// Local servers need no `key`.
  public init(server: OpenAIServer, key: APIKey? = nil) {
    // A request to this Mac must not go through a proxy somewhere else.
    let send = HTTP.transport(timeout: server.timeout, usesProxies: server.destination != .thisMac)
    self.init(server: server, key: key, send: send)
  }

  init(
    server: OpenAIServer, key: APIKey?, language: String = AnswerLanguage.current,
    send: @escaping HTTP.Transport
  ) {
    self.language = language
    self.server = server
    self.key = key
    self.send = send
  }

  public func classify(_ card: FolderCard) async throws -> Classification {
    var request = try request("chat/completions")
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try body(for: card)
    return try Self.classification(from: try await HTTP.answer(to: request, send: send))
  }

  /// The "Test" button. It sends nothing about any folder and costs nothing.
  public func test() async throws {
    // OpenRouter lists its models to anyone: only this address checks the key.
    if server.baseURL.host()?.lowercased() == "openrouter.ai" {
      guard key != nil else { throw ClassifierError.missingKey }
      _ = try await HTTP.answer(to: request("key"), send: send)
    }
    let names = try await models()
    // A list that can't be read proves nothing either way. Ollama adds `:latest`.
    guard names.isEmpty || names.contains(server.model) || names.contains("\(server.model):latest") else {
      throw KeyTestFailure.unknownModel
    }
  }

  /// The models the server offers, by name.
  public func models() async throws -> [String] {
    let data = try await HTTP.answer(to: request("models"), send: send)
    let list = try? JSONDecoder().decode(ModelList.self, from: data)
    return (list?.data ?? []).map(\.id).sorted()
  }

  private func request(_ path: String) throws -> URLRequest {
    var request = URLRequest(url: server.baseURL.appending(path: path))
    request.timeoutInterval = server.timeout
    if let key {
      guard server.destination == .thisMac || server.baseURL.scheme?.lowercased() == "https" else {
        throw ClassifierError.insecureAddress
      }
      request.setValue("Bearer \(key.reveal())", forHTTPHeaderField: "Authorization")
    }
    return request
  }
}

// MARK: - Messages

private struct ModelList: Decodable {
  struct Model: Decodable {
    let id: String
  }

  let data: [Model]
}

/// The parts of a chat completion that are read.
private struct Completion: Decodable {
  let choices: [Choice]
}

private struct Choice: Decodable {
  let message: Message
}

private struct Message: Decodable {
  let content: String?
}

extension OpenAICompatibleProvider {
  private func body(for card: FolderCard) throws -> Data {
    let request: [String: Any] = [
      "model": server.model,
      "stream": false,
      "messages": [
        ["role": "system", "content": ModelPrompt.instructions(in: language)],
        ["role": "user", "content": try ModelPrompt.message(for: card)],
      ],
      "response_format": [
        "type": "json_schema",
        "json_schema": ["name": "classification", "strict": true, "schema": ModelPrompt.schema],
      ],
    ]
    return try JSONSerialization.data(withJSONObject: request, options: [.sortedKeys, .withoutEscapingSlashes])
  }

  /// A refusal, a cut-off answer or one that is not the JSON asked for is
  /// `noAnswer`.
  private static func classification(from data: Data) throws -> Classification {
    guard
      let completion = try? JSONDecoder().decode(Completion.self, from: data),
      let content = completion.choices.first?.message.content
    else { throw ClassifierError.noAnswer }
    return try ModelPrompt.classification(from: content)
  }
}
