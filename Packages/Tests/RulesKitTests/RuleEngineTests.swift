import Foundation
@testable import RulesKit
import Testing

/// Every rule needs paths it must match and paths it must not.
private struct Example {
  let matching: [String]
  let other: [String]
}

private let examples: [String: Example] = [
  "user.documents": Example(
    matching: ["~/Documents", "~/Desktop", "~/documents/taxes"], other: ["~/Documents-old", "/tmp/Documents"]
  ),
  "user.pictures": Example(matching: ["~/Pictures/Library.photoslibrary"], other: ["~/Movies"]),
  "user.mail": Example(matching: ["~/Library/Mail/V10"], other: ["~/Library/Mail Downloads"]),
  "user.keychains": Example(matching: ["~/Library/Keychains"], other: ["~/Library/Keys"]),
  "user.icloud": Example(matching: ["~/Library/Mobile Documents/com~apple~CloudDocs"], other: ["~/Library/Mobile"]),
  "xcode.derived-data": Example(
    matching: ["~/Library/Developer/Xcode/DerivedData", "~/Library/Developer/Xcode/DerivedData/App-abc/Build"],
    other: ["~/Library/Developer/Xcode", "~/Projects/DerivedData"]
  ),
  "xcode.device-support": Example(
    matching: ["~/Library/Developer/Xcode/iOS DeviceSupport/iPhone 27.0"],
    other: ["~/Library/Developer/Xcode/UserData"]
  ),
  "xcode.archives": Example(
    matching: ["~/Library/Developer/Xcode/Archives/2026-12-22"], other: ["~/Library/Developer/Xcode/Products"]
  ),
  "simulators.caches": Example(
    matching: ["~/Library/Developer/CoreSimulator/Caches/dyld"], other: ["~/Library/Developer/CoreSimulator"]
  ),
  "simulators.devices": Example(
    matching: ["~/Library/Developer/CoreSimulator/Devices/ABC"], other: ["~/Library/Developer/CoreSimulator/Temp"]
  ),
  "simulators.runtimes": Example(
    matching: ["/Library/Developer/CoreSimulator/Volumes/iOS_23A", "/Library/Developer/CoreSimulator/Images"],
    other: ["/Library/Developer/CoreSimulator", "~/Library/Developer/CoreSimulator/Images"]
  ),
  "npm.cache": Example(matching: ["~/.npm/_cacache/content-v2"], other: ["~/.npm", "~/app/_cacache"]),
  "pnpm.store": Example(matching: ["~/Library/pnpm/store/v3", "~/.pnpm-store"], other: ["~/Library/pnpm"]),
  "yarn.cache": Example(matching: ["~/Library/Caches/Yarn", "~/.yarn/berry/cache"], other: ["~/.yarn"]),
  "gradle.cache": Example(
    matching: ["~/.gradle/caches/modules-2", "~/.gradle/wrapper/dists"], other: ["~/.gradle", "~/app/.gradle/caches"]
  ),
  "kotlin.konan": Example(matching: ["~/.konan/dependencies"], other: ["~/app/.konan"]),
  "android.avd": Example(matching: ["~/.android/avd/Pixel.avd"], other: ["~/.android"]),
  "cocoapods.cache": Example(matching: ["~/Library/Caches/CocoaPods/Pods"], other: ["~/.cocoapods"]),
  "homebrew.cache": Example(matching: ["~/Library/Caches/Homebrew/downloads"], other: ["~/Library/Caches"]),
  "runner.work": Example(
    matching: ["~/actions-runner/_work/repo", "/opt/actions-runner-2/_work"],
    other: ["~/actions-runner", "~/project/_work"]
  ),
  "runner.diag": Example(matching: ["~/ci/actions-runner/_diag"], other: ["~/project/_diag"]),
  "docker.data": Example(
    matching: ["~/Library/Containers/com.docker.docker/Data/vms"],
    other: ["~/Library/Containers/com.example.app"]
  ),
]

struct RuleEngineTests {
  private let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)

  private func url(_ path: String) -> URL {
    URL(filePath: path.replacingOccurrences(of: "~", with: "/Users/someone", options: .anchored))
  }

  private func engine() throws -> RuleEngine {
    RuleEngine(rules: try RuleEngine.builtInRules(), home: home)
  }

  @Test func everyRuleHasExamples() throws {
    let ids = try RuleEngine.builtInRules().map(\.id)
    #expect(Set(ids).count == ids.count)
    #expect(Set(ids) == Set(examples.keys))
  }

  @Test(arguments: examples.keys.sorted())
  func matchesItsExamplesAndNothingElse(id: String) throws {
    let example = try #require(examples[id])
    let engine = try engine()
    for path in example.matching {
      #expect(engine.verdict(for: url(path)).ruleID == id, "\(path)")
    }
    for path in example.other {
      #expect(engine.verdict(for: url(path)).ruleID != id, "\(path)")
    }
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
