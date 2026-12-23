import Foundation
import Testing

@testable import ClassifierKit

/// A made-up folder with the answer a person would give.
struct LabeledFolder: Decodable {
  let path: String
  var subfolders: [String]?
  var extensions: [String]?
  /// Names accepted for the owner. None means nobody could tell.
  let owners: [String]
  let kind: Classification.Kind

  var card: FolderCard {
    let home = URL(filePath: "/Users/someone")
    let folder = path.hasPrefix("~/") ? home.appending(path: String(path.dropFirst(2))) : URL(filePath: path)
    return FolderCard(
      folder: folder, home: home, largestSubfolders: subfolders ?? [], commonExtensions: extensions ?? [],
      fileCount: 100, sizeInBytes: 500_000_000
    )
  }

  func isOwner(_ owner: String?) -> Bool {
    guard let owner else { return owners.isEmpty }
    return owners.contains { $0.caseInsensitiveCompare(owner) == .orderedSame }
  }

  /// `labeled-folders-holdout` is for checking a change to a prompt: don't tune against it.
  static func all(_ name: String = "labeled-folders") throws -> [Self] {
    let file = try #require(Bundle.module.url(forResource: name, withExtension: "json"))
    return try JSONDecoder().decode([Self].self, from: Data(contentsOf: file))
  }
}

/// How often a provider gets owner and kind right. No answer counts as wrong.
struct Accuracy: Equatable, CustomStringConvertible {
  var folders = 0
  var rightOwners = 0
  var rightKinds = 0

  var description: String { "owner \(rightOwners)/\(folders), kind \(rightKinds)/\(folders)" }

  static func measure(_ provider: any AIProvider, on set: [LabeledFolder]) async -> Self {
    var result = Self()
    for folder in set {
      result.folders += 1
      guard let answer = try? await provider.classify(folder.card) else { continue }
      if folder.isOwner(answer.owner) { result.rightOwners += 1 }
      if answer.kind == folder.kind { result.rightKinds += 1 }
    }
    return result
  }
}

@Suite struct AccuracyTests {
  @Test func theSetCoversEveryKindWithoutRepeats() throws {
    let set = try LabeledFolder.all()
    #expect(Set(set.map(\.kind)) == [.cache, .build, .log, .model, .userData, .unknown])
    #expect(Set(set.map(\.path)).count == set.count)
    #expect(set.allSatisfy { $0.path.hasPrefix("~/") || $0.path.hasPrefix("/Library/") })
  }

  @Test func countsOwnerAndKindApart() async throws {
    let set = [
      LabeledFolder(path: "~/a", owners: ["Tool"], kind: .cache),
      LabeledFolder(path: "~/b", owners: [], kind: .log),
      LabeledFolder(path: "~/c", owners: ["Tool"], kind: .build),
    ]
    let provider = FakeProvider(answers: [
      "~/a": Classification(owner: "tool", kind: .log, isSafeToDelete: false, confidence: 1, explanation: ""),
      "~/b": Classification(owner: nil, kind: .log, isSafeToDelete: false, confidence: 1, explanation: ""),
    ])
    let result = await Accuracy.measure(provider, on: set)
    #expect(result == Accuracy(folders: 3, rightOwners: 2, rightKinds: 1))
  }
}
