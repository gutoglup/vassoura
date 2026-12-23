import Dependencies
import Foundation
import Testing

@testable import ClassifierKit

private let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)

private func card(_ path: String, subfolders: [String] = []) -> FolderCard {
  FolderCard(
    folder: URL(filePath: path, directoryHint: .isDirectory), home: home, largestSubfolders: subfolders,
    fileCount: 3, sizeInBytes: 10
  )
}

@Suite struct FolderCardTests {
  @Test(arguments: [
    ("/Users/someone", "~"),
    ("/Users/someone/Library/Caches", "~/Library/Caches"),
    ("/users/Someone/tmp", "~/tmp"),
    ("/Users/someone-else/tmp", "/Users/someone-else/tmp"),
    ("/Library/Logs", "/Library/Logs"),
  ])
  func writesTheHomeFolderAsTilde(path: String, expected: String) {
    let shown = card(path).path
    #expect(shown == expected || shown == expected + "/")
  }

  @Test func keepsOnlyAFewSubfolderNames() {
    let subfolders = (0..<20).map { "/Users/someone/project/part\($0)" }
    let sent = card("/Users/someone/project", subfolders: subfolders)
    #expect(sent.largestSubfolders == (0..<10).map { "part\($0)" })
  }

  @Test func neverEncodesTheAccountName() throws {
    let sent = card("/Users/someone/project", subfolders: ["/Users/someone/project/dist"])
    let text = try #require(String(bytes: try JSONEncoder().encode(sent), encoding: .utf8))
    #expect(!text.contains("someone"))
  }
}

@Suite struct ClassificationTests {
  private func decode(_ json: String) throws -> Classification {
    try JSONDecoder().decode(Classification.self, from: Data(json.utf8))
  }

  @Test func readsAStructuredAnswer() throws {
    let answer = try decode(
      #"{"owner":"Tool","kind":"cache","safeToDelete":true,"confidence":0.5,"explanation":"A cache."}"#
    )
    let expected = Classification(
      owner: "Tool", kind: .cache, isSafeToDelete: true, confidence: 0.5, explanation: "A cache."
    )
    #expect(answer == expected)
  }

  @Test func tidiesWhatAProviderWrites() throws {
    let long = String(repeating: "a", count: 400)
    let answer = try decode(
      #"{"owner":"  ","kind":"malware","safeToDelete":false,"confidence":7,"explanation":"one\n\#(long)"}"#
    )
    #expect(answer.owner == nil)
    #expect(answer.kind == .unknown)
    #expect(answer.confidence == 1)
    #expect(answer.explanation.count == Classification.explanationLimit)
    #expect(!answer.explanation.contains("\n"))
  }

  @Test func rejectsAnAnswerWithoutAVerdict() {
    #expect(throws: DecodingError.self) {
      try decode(#"{"kind":"cache","confidence":1,"explanation":"A cache."}"#)
    }
  }
}

@Suite struct ProviderTests {
  @Test func noProviderIsTheDefaultAfterInstall() async {
    let provider = withDependencies {
      $0.context = .live
    } operation: {
      @Dependency(\.aiProvider) var provider
      return provider
    }
    #expect(provider is NoProvider)
    await #expect(throws: ClassifierError.noProvider) {
      try await provider.classify(card("/Users/someone/tmp"))
    }
  }

  @Test func fakeAnswersFromItsRecordings() async throws {
    let answer = try await FakeProvider.recorded.classify(card("/Users/someone/old-stuff"))
    #expect(answer.kind == .unknown)
    #expect(!answer.isSafeToDelete)
  }

  @Test func fakeSaysWhenItHasNoRecording() async {
    await #expect(throws: ClassifierError.noRecordedAnswer) {
      try await FakeProvider.recorded.classify(card("/Users/someone/other"))
    }
  }
}
