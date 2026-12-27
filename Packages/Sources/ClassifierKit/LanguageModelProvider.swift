import FoundationModels

/// Any model that speaks Foundation Models' `LanguageModel`, from macOS 27.
///
/// Unlike `AppleProvider`, the model may run anywhere: whoever offers one to the
/// person has to say where the folder names go.
@available(macOS 27.0, *)
public struct LanguageModelProvider: AIProvider {
  private let adapter: AppleProvider

  public init(model: some LanguageModel) {
    // The protocol has no availability to ask about: a failure says it.
    adapter = AppleProvider(
      isAvailable: { true },
      generate: { prompt in
        try await AppleProvider.answer(
          prompt, in: LanguageModelSession(model: model, instructions: AppleProvider.instructions())
        )
      }
    )
  }

  public func classify(_ card: FolderCard) async throws -> Classification {
    try await adapter.classify(card)
  }
}
