/// Answers from a fixed list, for tests and previews. No network, no model.
public struct FakeProvider: AIProvider {
  /// Keyed by the card's path.
  private let answers: [String: Classification]

  public init(answers: [String: Classification]) {
    self.answers = answers
  }

  public func classify(_ card: FolderCard) async throws -> Classification {
    guard let answer = answers[card.path] else { throw ClassifierError.noRecordedAnswer }
    return answer
  }

  /// Made-up folders covering a sure answer, a risky one and an unsure one.
  public static let recorded = Self(answers: [
    "~/Library/Caches/com.example.editor": Classification(
      owner: "Example Editor", kind: .cache, isSafeToDelete: true, confidence: 0.92,
      explanation: "Cached previews that the editor builds again when it needs them."
    ),
    "~/Library/Application Support/ExampleNotes": Classification(
      owner: "Example Notes", kind: .userData, isSafeToDelete: false, confidence: 0.81,
      explanation: "It looks like the notes themselves, so removing it would lose them."
    ),
    "~/old-stuff": Classification(
      owner: nil, kind: .unknown, isSafeToDelete: false, confidence: 0.15,
      explanation: "Nothing in the names says what made this folder."
    ),
  ])
}
