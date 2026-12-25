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
    hinted.owner = names.lazy.compactMap(owner).first
    if let kind = names.lazy.compactMap({ Self.kinds[$0.lowercased()] }).first {
      hinted.explanation = String(localized: """
        No rule recognizes this folder, but its path suggests \(String(localized: String.LocalizationValue(kind))). \
        Look inside before removing anything.
        """)
    }
    return hinted
  }

  private static let kinds = [
    "caches": "a cache", "cache": "a cache",
    "tmp": "temporary files", "temp": "temporary files",
    "logs": "logs", "log": "logs",
    "deriveddata": "Xcode build output",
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
