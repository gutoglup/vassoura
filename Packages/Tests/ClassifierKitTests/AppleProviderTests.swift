import Foundation
import FoundationModels
import Testing

@testable import ClassifierKit

private func card() -> FolderCard {
  FolderCard(
    folder: URL(filePath: "/Users/someone/Library/Caches/tool"), home: URL(filePath: "/Users/someone"),
    fileCount: 1, sizeInBytes: 1
  )
}

private func provider(answering answer: AppleProvider.Answer, isAvailable: Bool = true) -> AppleProvider {
  AppleProvider(isAvailable: { isAvailable }, generate: { _ in answer })
}

private let answer = AppleProvider.Answer(
  owner: "", kind: "cache", safeToDelete: true, confidence: 0.5, explanation: "A cache."
)

@Suite struct AppleProviderTests {
  @Test func mapsTheAnswerToTheProtocol() async throws {
    let result = try await provider(answering: answer).classify(card())
    let expected = Classification(
      owner: nil, kind: .cache, isSafeToDelete: true, confidence: 0.5, explanation: "A cache."
    )
    #expect(result == expected)
  }

  @Test func asksNothingWhenTheModelIsUnavailable() async {
    await #expect(throws: ClassifierError.providerUnavailable) {
      try await provider(answering: answer, isAvailable: false).classify(card())
    }
  }

  @Test func readsWhyTheModelIsUnavailable() {
    #expect(AppleProvider.Availability(.available) == .available)
    #expect(AppleProvider.Availability(.unavailable(.deviceNotEligible)) == .unsupportedMac)
    #expect(AppleProvider.Availability(.unavailable(.appleIntelligenceNotEnabled)) == .appleIntelligenceOff)
    #expect(AppleProvider.Availability(.unavailable(.modelNotReady)) == .modelNotReady)
  }

  @Test func sendsTheCardAndNothingElse() throws {
    let prompt = try AppleProvider.prompt(for: card())
    #expect(prompt.contains(#""path":"~/Library/Caches/tool""#))
    #expect(!prompt.contains("someone"))
  }
}

/// Asks the real model about the labeled set, so it only runs on request:
/// `VASSOURA_MODEL_TESTS=1 swift test --package-path Packages --filter RealAppleModel`
///
/// The model changes with macOS. Run it after an update and record the result.
@Suite struct RealAppleModelTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["VASSOURA_MODEL_TESTS"] == "1"))
  func measuresTheLabeledSet() async throws {
    try #require(AppleProvider.availability == .available)
    let provider = AppleProvider()
    var wronglySafe: [String] = []
    for folder in try LabeledFolder.all() {
      do {
        let answer = try await provider.classify(folder.card)
        print("\(folder.path) -> \(answer.owner ?? "-") | \(answer.kind.rawValue) | safe \(answer.isSafeToDelete)")
        if answer.isSafeToDelete, [.userData, .unknown].contains(folder.kind) { wronglySafe.append(folder.path) }
      } catch {
        print("\(folder.path) -> no answer: \(error)")
      }
    }
    let result = await Accuracy.measure(provider, on: try LabeledFolder.all())
    print("\(AppleProvider.name): \(result), wrongly safe to delete \(wronglySafe.count): \(wronglySafe)")
    #expect(result.folders > 0)
  }
}
