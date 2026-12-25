import Foundation

/// The project that owns a `node_modules` folder, as found on disk.
public struct NodeProject: Equatable, Sendable {
  public enum PackageManager: String, Equatable, Sendable {
    case npm
    case yarn = "Yarn"
    case pnpm
    case bun = "Bun"

    var installCommand: String {
      switch self {
      case .npm: "npm install"
      case .yarn: "yarn install"
      case .pnpm: "pnpm install"
      case .bun: "bun install"
      }
    }
  }

  public enum Changes: Equatable, Sendable {
    case none
    case uncommitted
    /// Git doesn't track the project, so nothing can be confirmed.
    case notTracked
    /// The check could not be made or finished.
    case unknown
  }

  /// From the lockfile. `nil` when there is none.
  public var packageManager: PackageManager?
  /// Newest date among the lockfile, git activity and source files. Never a
  /// date from `node_modules`. `nil` when the project couldn't be read in full.
  public var lastActive: Date?
  public var changes: Changes

  public init(packageManager: PackageManager?, lastActive: Date?, changes: Changes) {
    self.packageManager = packageManager
    self.lastActive = lastActive
    self.changes = changes
  }

  /// A project is quiet after this long without activity.
  public static let quietAfter: TimeInterval = 30 * 24 * 60 * 60

  /// Only a quiet project, with a lockfile and nothing uncommitted, is offered.
  /// Anything that couldn't be confirmed leaves the choice to a person.
  public func verdict(now: Date) -> FolderVerdict {
    let install = packageManager?.installCommand ?? "npm install"
    let isQuiet = lastActive.map { now.timeIntervalSince($0) > Self.quietAfter } ?? false
    let status: FolderVerdict.Status
    let reason: String
    switch changes {
    case .uncommitted:
      (status, reason) = (.review, String(localized: "The project has uncommitted changes, so it is never suggested."))
    case .notTracked:
      (status, reason) = (.review, String(localized: """
        Git doesn't track this project, so its changes can't be checked.
        """))
    case .unknown:
      (status, reason) = (.review, String(localized: "Vassoura couldn't check this project for uncommitted changes."))
    case .none where lastActive == nil:
      (status, reason) = (.review, String(localized: "Vassoura couldn't read the whole project."))
    case .none where !isQuiet:
      (status, reason) = (.review, String(localized: "The project was active in the last 30 days."))
    case .none where packageManager == nil:
      (status, reason) = (.review, String(localized: """
        There is no lockfile, so reinstalling may bring different versions.
        """))
    case .none:
      (status, reason) = (.canSweep, String(localized: "The project is quiet and has nothing uncommitted."))
    }
    return FolderVerdict(
      status: status,
      owner: packageManager?.rawValue ?? "Node.js",
      explanation: String(localized: "Packages this project downloaded. Run \(install) to bring them back. \(reason)"),
      ruleID: "node_modules"
    )
  }
}
