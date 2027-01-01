import Foundation
@testable import RulesKit
import Testing

struct RuleEngineTests {
  private let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)

  private func url(_ path: String) -> URL {
    URL(filePath: path.replacingOccurrences(of: "~", with: "/Users/someone", options: .anchored))
  }

  @Test func everyRuleExplainsItselfInASentence() throws {
    for rule in try RuleEngine.builtInRules() {
      let shown = String(localized: String.LocalizationValue(rule.explanation), bundle: RuleEngine.textBundle)
      // A lookup that fails shows the key.
      #expect(shown != rule.explanation, "\(rule.explanation)")
    }
  }

  private func engine() throws -> RuleEngine {
    RuleEngine(rules: try RuleEngine.builtInRules(), home: home)
  }

  @Test func everyRuleHasAUniqueIdAndExamples() throws {
    let rules = try RuleEngine.builtInRules()
    #expect(Set(rules.map(\.id)).count == rules.count)
    for rule in rules {
      #expect(rule.examples?.matching.isEmpty == false, "\(rule.id)")
      #expect(rule.examples?.other.isEmpty == false, "\(rule.id)")
    }
  }

  @Test func everyRuleMatchesItsExamplesAndNothingElse() throws {
    let engine = try engine()
    for rule in try RuleEngine.builtInRules() {
      for path in rule.examples?.matching ?? [] {
        #expect(engine.verdict(for: url(path)).ruleID == rule.id, "\(rule.id): \(path)")
      }
      for path in rule.examples?.other ?? [] {
        #expect(engine.verdict(for: url(path)).ruleID != rule.id, "\(rule.id): \(path)")
      }
    }
  }

  /// AI models and Maven hold what can't always be downloaded again, so they are never offered already selected.
  @Test func modelsAndMavenAreNeverSafe() throws {
    for rule in try RuleEngine.builtInRules() where rule.kind == .model || rule.id == "maven.repository" {
      #expect(rule.risk == .manual, "\(rule.id)")
    }
  }

  /// Two rules for the same folder would make the order of the files matter.
  @Test func noExampleIsClaimedByTwoRules() throws {
    let rules = try RuleEngine.builtInRules()
    for path in rules.flatMap({ $0.examples?.matching ?? [] }) {
      let ids = rules.filter { RuleEngine(rules: [$0], home: home).verdict(for: url(path)).ruleID != nil }.map(\.id)
      #expect(ids.count == 1, "\(path): \(ids)")
    }
  }

  /// A suggested command is copied to a terminal, so it is held to known tools.
  @Test func commandsOnlyCallKnownTools() throws {
    let tools: Set = ["brew", "docker", "go", "hf", "npm", "pip", "pnpm", "pod", "uv", "xcrun", "yarn"]
    for command in try RuleEngine.builtInRules().compactMap(\.command) {
      #expect(tools.contains(String(command.prefix { $0 != " " })), "\(command)")
      #expect(!command.contains { ";|&$`\n\\".contains($0) }, "\(command)")
    }
  }

  @Test func aSafeRuleNeverCoversAWholeHomeOrLibraryFolder() throws {
    let tooBroad = ["~", "~/Library", "~/Library/Caches", "~/Library/Application Support", "~/Library/Developer"]
    for rule in try RuleEngine.builtInRules() where rule.risk == .safe {
      for path in rule.paths {
        #expect(!tooBroad.contains(path) && !path.hasSuffix("/*"), "\(rule.id): \(path)")
      }
    }
  }

  @Test func aFileOfAnotherVersionIsRejected() {
    #expect(throws: (any Error).self) { try RuleEngine.rules(in: Data(#"{"version":2,"rules":[]}"#.utf8)) }
  }

  @Test func protectionWinsOverAnythingInsideIt() throws {
    let verdict = try engine().verdict(for: url("~/Documents/actions-runner/_diag"))
    #expect(verdict.status == .protected)
    #expect(verdict.ruleID == "user.documents")
  }

  @Test func userDataIsNeverSweepable() throws {
    for rule in try RuleEngine.builtInRules() where rule.kind == .userData {
      #expect(rule.risk != .safe, "\(rule.id)")
    }
  }

  /// An editor's caches are Review until a person has seen them come back; its settings and extensions are never matched.
  @Test func editorCachesAreReviewAndLeaveTheUserFolderAlone() throws {
    let rules = try RuleEngine.builtInRules()
    #expect(rules.first { $0.id == "vscode.cache" }?.risk == .manual)
    #expect(try engine().verdict(for: url("~/Library/Application Support/Code/User/settings.json")).ruleID == nil)
    #expect(try engine().verdict(for: url("~/Library/Application Support/Code/User/workspaceStorage/a")).ruleID == nil)
  }

  /// Bundler's and RubyGems' settings and credentials are not caches.
  @Test func gemSettingsAndCredentialsAreNotCaches() throws {
    #expect(try engine().verdict(for: url("~/.bundle/config")).ruleID == nil)
    #expect(try engine().verdict(for: url("~/.gem/credentials")).ruleID == nil)
  }

  @Test func archivesAndVirtualDevicesAreNeverAutomatic() throws {
    let risks = Dictionary(uniqueKeysWithValues: try RuleEngine.builtInRules().map { ($0.id, $0.risk) })
    for id in ["xcode.archives", "android.avd", "docker.data"] {
      #expect(risks[id] == .manual, "\(id)")
    }
  }

  @Test func anUnknownFolderNeedsReview() throws {
    #expect(try engine().verdict(for: url("~/Projects")) == .unrecognized)
  }
}
