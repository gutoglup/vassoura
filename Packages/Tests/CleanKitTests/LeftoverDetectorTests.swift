@testable import CleanKit
import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let old = now.addingTimeInterval(-120 * 24 * 60 * 60)
private let recent = now.addingTimeInterval(-10 * 24 * 60 * 60)
private let none = LeftoverEnvironment(installed: [], running: [])

private func candidate(
  _ name: String = "com.example.app",
  root: LeftoverCandidate.Root = .caches,
  changed: Date? = old,
  knownRule: Bool = false,
  protected: Bool = false
) -> LeftoverCandidate {
  guard let location = LeftoverCandidate.Location(libraryPath: "\(root.rawValue)/\(name)") else {
    preconditionFailure("The test folder \(name) is not a location")
  }
  return LeftoverCandidate(
    location: location,
    lastChange: changed,
    belongsToKnownRule: knownRule,
    isProtected: protected
  )
}

private func leftover(_ candidate: LeftoverCandidate, in environment: LeftoverEnvironment = none) -> Bool {
  LeftoverDetector.isLeftover(candidate, in: environment, now: now)
}

struct LeftoverDetectorTests {
  @Test func anOldFolderOfAnAppThatIsGoneIsALeftover() {
    #expect(leftover(candidate()))
  }

  // Condition 1: a full bundle identifier, not a plain name.
  @Test func aPlainNameIsNotALeftover() {
    #expect(!leftover(candidate("Example")))
    #expect(!leftover(candidate("com.example")))
    #expect(!leftover(candidate("com..app")))
    #expect(!leftover(candidate("com.example app.x")))
  }

  // Condition 2: no installed app with the identifier, or one it belongs to.
  @Test func anInstalledAppIsNotALeftover() {
    let env = LeftoverEnvironment(installed: ["com.example.app"], running: [])
    #expect(!leftover(candidate(), in: env))
  }

  @Test func aHelperOfAnInstalledAppIsNotALeftover() {
    let helper = LeftoverEnvironment(installed: ["com.example.app.helper"], running: [])
    #expect(!leftover(candidate(), in: helper))
  }

  @Test func theAppOfAnInstalledHelperIsNotALeftover() {
    let app = LeftoverEnvironment(installed: ["com.example.app"], running: [])
    #expect(!leftover(candidate("com.example.app.helper"), in: app))
  }

  @Test func anotherAppWithTheSameStartIsStillALeftover() {
    let other = LeftoverEnvironment(installed: ["com.example.appendix"], running: [])
    #expect(leftover(candidate(), in: other))
  }

  // Condition 3: nothing changed in the last 90 days.
  @Test func aRecentlyChangedFolderIsNotALeftover() {
    #expect(!leftover(candidate(changed: recent)))
  }

  @Test func aFolderWithUnknownChangesIsNotALeftover() {
    #expect(!leftover(candidate(changed: nil)))
  }

  // Condition 4: not Apple, not a known rule, not protected.
  @Test func appleFoldersAreNotLeftovers() {
    #expect(!leftover(candidate("com.apple.Safari")))
  }

  @Test func aFolderOfAKnownRuleIsNotALeftover() {
    #expect(!leftover(candidate(knownRule: true)))
  }

  @Test func aProtectedFolderIsNotALeftover() {
    #expect(!leftover(candidate(protected: true)))
  }

  // Condition 5: nothing with that identifier is running.
  @Test func aRunningAppIsNotALeftover() {
    let env = LeftoverEnvironment(installed: [], running: ["com.example.app"])
    #expect(!leftover(candidate(), in: env))
  }

  @Test func aRunningHelperIsNotALeftover() {
    let env = LeftoverEnvironment(installed: [], running: ["com.example.app.agent"])
    #expect(!leftover(candidate(), in: env))
  }

  // Never deletes: these folders are not even candidates.
  @Test func groupContainersAndPreferencesAreNotLocations() {
    #expect(LeftoverCandidate.Location(libraryPath: "Group Containers/group.com.example.app") == nil)
    #expect(LeftoverCandidate.Location(libraryPath: "Preferences/com.example.app.plist") == nil)
  }

  @Test func onlyAFolderDirectlyInsideAnAllowedRootIsALocation() {
    #expect(LeftoverCandidate.Location(libraryPath: "Caches/com.example.app/sub") == nil)
    #expect(LeftoverCandidate.Location(libraryPath: "Caches") == nil)
    #expect(LeftoverCandidate.Location(libraryPath: "Caches/") == nil)
    #expect(LeftoverCandidate.Location(libraryPath: "Application Support/com.example.app")?.root == .applicationSupport)
  }

  // The check is made again right before a move: if the app came back, it is not a leftover.
  @Test func anAppThatCameBackIsNoLongerALeftover() {
    #expect(leftover(candidate()))
    let back = LeftoverEnvironment(installed: ["com.example.app"], running: [])
    #expect(!leftover(candidate(), in: back))
  }
}
