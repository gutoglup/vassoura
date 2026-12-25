@testable import ClassifierKit
import Foundation
import FoundationModels
import Testing

struct NoAnswerTests {
  @Test func readsTheErrorsOfMacOS26() {
    let context = LanguageModelSession.GenerationError.Context(debugDescription: "")
    #expect(AppleProvider.isNoAnswer(LanguageModelSession.GenerationError.guardrailViolation(context)))
    #expect(AppleProvider.isNoAnswer(LanguageModelSession.GenerationError.decodingFailure(context)))
    #expect(!AppleProvider.isNoAnswer(LanguageModelSession.GenerationError.rateLimited(context)))
    #expect(!AppleProvider.isNoAnswer(CancellationError()))
  }
}

/// A model that always answers with the same text.
@available(macOS 27.0, *)
private struct CannedModel: LanguageModel {
  struct Executor: LanguageModelExecutor {
    init(configuration: String) {}

    func prewarm(model: CannedModel, transcript: Transcript) {}

    nonisolated(nonsending) func respond(
      to request: LanguageModelExecutorGenerationRequest, model: CannedModel,
      streamingInto channel: LanguageModelExecutorGenerationChannel
    ) async throws {
      await channel.send(.response(action: .appendText(model.text, tokenCount: 1)))
    }
  }

  let text: String
  var capabilities: LanguageModelCapabilities { LanguageModelCapabilities([.guidedGeneration]) }
  var executorConfiguration: String { text }
}

/// Runs only on macOS 27: the protocol doesn't exist before it.
struct LanguageModelProviderTests {
  private let card = FolderCard(
    folder: URL(filePath: "/Users/someone/Library/Caches/Example"), home: URL(filePath: "/Users/someone"),
    fileCount: 1, sizeInBytes: 1
  )

  @Test @available(macOS 27.0, *)
  func neverCallsUserDataSafeWhateverTheModelSays() async throws {
    let model = CannedModel(text: """
      {"owner":"Example","kind":"userData","safeToDelete":true,"confidence":1,"explanation":"Photos."}
      """)
    let answer = try await LanguageModelProvider(model: model).classify(card)
    #expect(answer.owner == "Example")
    #expect(!answer.isSafeToDelete)
  }
}
