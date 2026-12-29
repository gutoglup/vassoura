import Foundation
import SecretsKit
import Synchronization
import Testing

@testable import ClassifierKit

private let card = FolderCard(
  folder: URL(filePath: "/Users/someone/tool"), home: URL(filePath: "/Users/someone"), fileCount: 1, sizeInBytes: 1
)

/// What a provider would have sent, without sending it.
private func body(of classify: (@escaping HTTP.Transport) async throws -> Void) async -> String {
  let sent = Mutex("")
  try? await classify { request in
    sent.withLock { $0 = String(bytes: request.httpBody ?? Data(), encoding: .utf8) ?? "" }
    throw URLError(.cancelled)
  }
  return sent.withLock { $0 }
}

@Suite struct AnswerLanguageTests {
  @Test(arguments: [
    ("de", "in German."), ("en", "in English."), ("es", "in Spanish."), ("fr", "in French."), ("ja", "in Japanese."),
    ("pt-BR", "in Portuguese (Brazil)."),
  ])
  func everyProviderAsksForTheLanguageOfTheApp(language: String, words: String) async throws {
    #expect(AppleProvider.instructions(in: language).contains(words))

    let server = try #require(OpenAIServer(address: "http://localhost:1234/v1", model: "a-model"))
    let openAI = await body { send in
      _ = try await OpenAICompatibleProvider(server: server, key: nil, language: language, send: send).classify(card)
    }
    #expect(openAI.contains(words))

    let key = try #require(APIKey("sk-ant-test-not-a-real-key"))
    let provider = await body { send in
      _ = try await AnthropicProvider(key: key, model: "a-model", language: language, send: send)?.classify(card)
    }
    #expect(provider.contains(words))
  }

  @Test func anotherLanguageIsAnotherQuestion() {
    var settings = AISettings()
    settings.provider = .anthropic
    let english = AIClient.asker(settings, language: "en")
    let portuguese = AIClient.asker(settings, language: "pt-BR")
    #expect(english != portuguese)
    // Neither is found by looking for the other.
    #expect(!(portuguese + "\n").hasPrefix(english + "\n"))
  }
}
