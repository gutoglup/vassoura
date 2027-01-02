import Foundation

/// A folder an app left in `~/Library` after it was removed. Only the decision
/// lives here: the caller gathers the facts, so the rules can be tested without
/// touching the disk.
struct LeftoverCandidate: Equatable, Sendable {
  /// The `~/Library` folders where apps keep data. `Group Containers` and
  /// `Preferences` are not here on purpose: the first are shared between apps,
  /// the second take almost no space.
  enum Root: String, CaseIterable, Sendable {
    case applicationSupport = "Application Support"
    case caches = "Caches"
    case containers = "Containers"
    case logs = "Logs"
    case httpStorages = "HTTPStorages"
    case webKit = "WebKit"
    case savedState = "Saved Application State"
  }

  /// A folder directly inside one of the roots, such as `Caches/com.example.app`.
  struct Location: Equatable, Sendable {
    let root: Root
    let name: String

    /// Reads a path relative to `~/Library`. Nil for anything that is not a
    /// folder directly inside an allowed root.
    init?(libraryPath: String) {
      let parts = libraryPath.split(separator: "/", omittingEmptySubsequences: false)
      guard parts.count == 2, let root = Root(rawValue: String(parts[0])), !parts[1].isEmpty else {
        return nil
      }
      self.root = root
      self.name = String(parts[1])
    }
  }

  let location: Location
  /// The newest change in the folder, or nil when it is not known.
  let lastChange: Date?
  /// The folder is one a known rule describes: its rule decides, not this check.
  let belongsToKnownRule: Bool
  /// The folder is protected, such as the home folder or a repository.
  let isProtected: Bool
}

/// What the Mac has right now, gathered just before a decision.
struct LeftoverEnvironment: Equatable, Sendable {
  /// Bundle identifiers of the apps found on this Mac, in any folder.
  let installed: [String]
  /// Bundle identifiers of the apps running now.
  let running: [String]
}

enum LeftoverDetector {
  /// A folder counts only when nothing in it changed this long ago.
  static let quietPeriod: TimeInterval = 90 * 24 * 60 * 60

  /// Whether the folder is a leftover of an app that is no longer here. All five
  /// conditions must hold; when any is in doubt, the folder is not offered.
  static func isLeftover(
    _ candidate: LeftoverCandidate,
    in environment: LeftoverEnvironment,
    now: Date
  ) -> Bool {
    let name = candidate.location.name
    guard isBundleIdentifier(name) else { return false }                          // 1
    guard !environment.installed.contains(where: { isRelated($0, name) }) else { return false }  // 2
    guard let lastChange = candidate.lastChange,
          now.timeIntervalSince(lastChange) >= quietPeriod else { return false } // 3
    guard !candidate.belongsToKnownRule, !candidate.isProtected,
          !name.hasPrefix("com.apple.") else { return false }                    // 4
    return !environment.running.contains(where: { isRelated($0, name) })        // 5
  }

  /// A full identifier has three or more parts, such as `com.example.app`, and
  /// only letters, digits and hyphens in each.
  static func isBundleIdentifier(_ name: String) -> Bool {
    let parts = name.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count >= 3 else { return false }
    return parts.allSatisfy { part in
      !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }
  }

  /// The same app, or one that belongs to it in either direction: a helper,
  /// an extension, or the app a helper belongs to.
  static func isRelated(_ first: String, _ second: String) -> Bool {
    first == second || first.hasPrefix(second + ".") || second.hasPrefix(first + ".")
  }
}
