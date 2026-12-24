import Foundation
import FoundationModels
import Synchronization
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

  @Test func asksAgainInSentencesAfterARefusal() async throws {
    let prompts = Mutex<[String]>([])
    let provider = AppleProvider(
      isAvailable: { true },
      generate: { prompt in
        let number = prompts.withLock {
          $0.append(prompt)
          return $0.count
        }
        if number == 1 { throw ClassifierError.noAnswer }
        return answer
      }
    )
    #expect(try await provider.classify(card()).kind == .cache)
    let sent = prompts.withLock { $0 }
    #expect(sent.count == 2)
    #expect(sent.last?.contains("~/Library/Caches/tool") == true)
    #expect(sent.allSatisfy { !$0.contains("someone") })
  }

  @Test(arguments: ["userData", "model", "unknown", "nonsense"])
  func neverCallsSafeWhatDoesNotComeBack(kind: String) async throws {
    var risky = answer
    risky.kind = kind
    #expect(try await !provider(answering: risky).classify(card()).isSafeToDelete)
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
/// `neverCallsSafeWhatDoesNotComeBack` covers what a wrong answer may claim.
@Suite struct RealAppleModelTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["VASSOURA_MODEL_TESTS"] == "1"))
  func measuresTheLabeledSets() async throws {
    try #require(AppleProvider.availability == .available)
    let provider = AppleProvider()
    for name in ["labeled-folders", "labeled-folders-holdout"] {
      let set = try LabeledFolder.all(name)
      let result = await Accuracy.measure(provider, on: set)
      print("\(AppleProvider.name) \(name): \(result)")
      #expect(result.folders > 0)
    }
  }
}
