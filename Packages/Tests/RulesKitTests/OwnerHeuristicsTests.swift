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
    ("/Users/someone/project/Caches", LocalizedStringResource.rulesKindCache),
    ("/Users/someone/project/tmp/build", .rulesKindTemporaryFiles),
    ("/Users/someone/project/Logs", .rulesKindLogs),
    ("/Users/someone/project/DerivedData", .rulesKindXcodeBuildOutput),
    ("/Users/someone/logs/cache", .rulesKindCache),
  ])
  func readsTheKindFromTheNearestName(path: String, kind: LocalizedStringResource) {
    let expected = String(localized: .rulesPathHintExplanation(kind: String(localized: kind)))
    #expect(hint(path).explanation == expected)
    // A lookup that fails shows the key.
    #expect(!expected.contains("rules."))
  }

  @Test func saysNothingMoreAboutAPlainName() {
    #expect(hint("/Users/someone/Projects") == .unrecognized)
  }

  @Test(arguments: [
    ("/Users/someone/Library/Developer", "Xcode"),
    ("/Users/someone/Library/Developer/Xcode/UserData", "Xcode"),
    ("/Users/someone/Library/Developer/CoreSimulator/Temp", "Simulator"),
    ("/Users/someone/Library/Developer/Something", "Xcode"),
    ("/Users/someone/.gradle/daemon", "Gradle"),
    ("/Users/someone/Library/Caches/org.swift.swiftpm", "Swift Package Manager"),
    ("/Users/someone/actions-runner-2/bin", "GitHub Actions runner"),
  ])
  func namesTheToolOfAKnownPlace(path: String, tool: String) {
    let verdict = hint(path)
    #expect(verdict.owner == tool)
    #expect(verdict.status == .review)
    #expect(verdict.ruleID == nil)
    #expect(verdict.command == nil)
  }

  @Test(arguments: ["/Users/someone/Developer/app", "/Users/someone/Xcode", "/Users/someone/Developer/Xcode"])
  func aPersonsOwnFoldersAreNotTheToolThatSharesTheirName(path: String) {
    #expect(hint(path).owner == nil)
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
