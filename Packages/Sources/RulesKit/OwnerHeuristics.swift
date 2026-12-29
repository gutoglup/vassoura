import AppKit
import Foundation
import Synchronization

/// Hints for a folder no rule knows, read from the names in its path.
///
/// A hint is only text: the folder stays `review`, gets no rule and so is never
/// selected, suggested or cleaned by a command because of it.
struct OwnerHeuristics: Sendable {
  /// The name of the installed app with this bundle identifier.
  var appName: @Sendable (_ bundleID: String) -> String?

  func hint(for folder: URL, _ verdict: FolderVerdict) -> FolderVerdict {
    guard verdict == .unrecognized else { return verdict }
    // Nearest first: the folder itself says more than what contains it.
    let names = folder.standardizedFileURL.pathComponents.reversed().filter { $0 != "/" }
    var hinted = verdict
    hinted.owner = Self.nearestOwner(names, appName: owner)
    if let kind = names.lazy.compactMap({ Self.kinds[$0.lowercased()] }).first {
      // Both lookups go through generated symbols: a key built at run time can
      // answer in another language than the sentence around it.
      hinted.explanation = String(localized: .rulesPathHintExplanation(kind: String(localized: kind)))
    }
    return hinted
  }

  /// Walks from the folder upwards: at each level, the installed app of a bundle
  /// identifier, then what the place is known to belong to. `names` are the
  /// folder's path, nearest first.
  private static func nearestOwner(_ names: [String], appName: (String) -> String?) -> String? {
    for (depth, name) in names.enumerated() {
      if let app = appName(name) { return app }
      if let tool = tools[name] { return tool }
      if name.hasPrefix("actions-runner") { return "GitHub Actions runner" }
      // The folders above this one, nearest first.
      let parents = names.dropFirst(depth + 1)
      if parents.starts(with: ["Developer", "Library"]), let tool = developer[name] { return tool }
      if name == "Developer", parents.first == "Library" { return "Xcode" }
    }
    return nil
  }

  /// Folder names that only one tool uses.
  private static let tools = [
    ".android": "Android", ".cocoapods": "CocoaPods", ".docker": "Docker", ".gradle": "Gradle",
    ".konan": "Kotlin/Native", ".npm": "npm", ".pnpm-store": "pnpm", ".yarn": "Yarn", "Homebrew": "Homebrew",
    "com.apple.dt.Xcode": "Xcode", "com.docker.docker": "Docker", "org.swift.swiftpm": "Swift Package Manager",
  ]

  /// What lives in `Library/Developer`.
  private static let developer = [
    "CoreSimulator": "Simulator", "Toolchains": "Swift", "Xcode": "Xcode", "XCTestDevices": "Xcode",
    "XCPGDevices": "Xcode",
  ]

  private static let kinds: [String: LocalizedStringResource] = [
    "caches": .rulesKindCache, "cache": .rulesKindCache,
    "tmp": .rulesKindTemporaryFiles, "temp": .rulesKindTemporaryFiles,
    "logs": .rulesKindLogs, "log": .rulesKindLogs,
    "deriveddata": .rulesKindXcodeBuildOutput,
  ]

  /// `com.company.app`, also with what macOS and helpers add around it, as in
  /// `group.com.company.app` or `com.company.app.savedState`.
  private func owner(_ name: String) -> String? {
    var parts = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    if parts.first == "group" { parts.removeFirst() }
    // Two parts would be a domain or a file name, not an app.
    while parts.count >= 3, parts.allSatisfy({ !$0.isEmpty && !$0.contains(" ") }) {
      if let app = appName(parts.joined(separator: ".")) { return app }
      parts.removeLast()
    }
    return nil
  }
}

extension OwnerHeuristics {
  /// Asks macOS once per identifier: a scan has thousands of folders.
  static func live() -> Self {
    let known = AppNames()
    return Self { known.name(of: $0) }
  }

  private final class AppNames: Sendable {
    private let names = Mutex<[String: String?]>([:])

    func name(of bundleID: String) -> String? {
      names.withLock { names in
        if let name = names[bundleID] { return name }
        let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
          .map { $0.deletingPathExtension().lastPathComponent }
        names.updateValue(name, forKey: bundleID)
        return name
      }
    }
  }
}
