import Foundation
@testable import RulesKit
import Testing

struct OwnerHeuristicsTests {
  private let heuristics = OwnerHeuristics { id in
    ["com.example.editor": "Editor", "com.example.editor.helper": "Editor Helper"][id]
  }

  private func hint(_ path: String) -> FolderVerdict {
    heuristics.hint(for: URL(filePath: path, directoryHint: .isDirectory), .unrecognized)
  }

  @Test(arguments: [
    ("/Users/someone/Library/Caches/com.example.editor", "Editor"),
    ("/Users/someone/Library/Containers/com.example.editor/Data/tmp", "Editor"),
    ("/Users/someone/Library/Group Containers/group.com.example.editor", "Editor"),
    ("/Users/someone/Library/Saved Application State/com.example.editor.savedState", "Editor"),
    ("/Users/someone/Library/Caches/com.example.editor.helper", "Editor Helper"),
  ])
  func namesTheAppOfABundleIdentifier(path: String, app: String) {
    #expect(hint(path).owner == app)
  }

  @Test(arguments: ["/Users/someone/com.example.missing", "/Users/someone/example.com", "/Users/someone/a..b"])
  func leavesTheOwnerUnknownWithoutAnInstalledApp(path: String) {
    #expect(hint(path).owner == nil)
  }

  @Test(arguments: [
    ("/Users/someone/project/Caches", "a cache"),
    ("/Users/someone/project/tmp/build", "temporary files"),
    ("/Users/someone/project/Logs", "logs"),
    ("/Users/someone/project/DerivedData", "Xcode build output"),
    ("/Users/someone/logs/cache", "a cache"),
  ])
  func readsTheKindFromTheNearestName(path: String, kind: String) {
    #expect(hint(path).explanation.contains("suggests \(kind)."))
  }

  @Test func saysNothingMoreAboutAPlainName() {
    #expect(hint("/Users/someone/Projects") == .unrecognized)
  }

  /// A hint must never be what gets a folder deleted.
  @Test(arguments: ["tmp", "Caches", "logs", "DerivedData", "com.example.editor"])
  func neverOffersAFolderForSweeping(name: String) {
    let verdict = hint("/Users/someone/\(name)")
    #expect(verdict.status == .review)
    #expect(verdict.ruleID == nil)
    #expect(verdict.command == nil)
  }

  @Test func leavesWhatARuleSaidAlone() throws {
    let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
    let engine = RuleEngine(rules: try RuleEngine.builtInRules(), home: home)
    for path in ["Documents/com.example.editor/tmp", "Library/Developer/Xcode/DerivedData"] {
      let folder = home.appending(path: path, directoryHint: .isDirectory)
      let verdict = engine.verdict(for: folder)
      #expect(heuristics.hint(for: folder, verdict) == verdict)
    }
  }
}
