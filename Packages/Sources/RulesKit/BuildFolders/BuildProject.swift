import Foundation

/// A build folder inside a project, and the state of that project.
public struct BuildProject: Equatable, Sendable {
  /// What wrote the folder, told by its contents.
  public enum Tool: Equatable, Sendable {
    /// Derived data, as `xcodebuild -derivedDataPath` leaves it.
    case xcode
    /// The `.build` folder of Swift Package Manager.
    case swiftPM
    /// The `target` folder of Cargo, the Rust build tool.
    case rust
    /// The `.next` folder of Next.js, which `next build` writes.
    case nextjs
    /// The `Pods` folder of CocoaPods, which `pod install` writes.
    case cocoapods
    /// A virtual environment of Python, made by `venv` or `uv venv`.
    case python

    public var owner: String {
      switch self {
      case .xcode: "Xcode"
      case .swiftPM: "Swift Package Manager"
      case .rust: "Cargo"
      case .nextjs: "Next.js"
      case .cocoapods: "CocoaPods"
      case .python: "Python"
      }
    }

    public var ruleID: String {
      switch self {
      case .xcode: "xcode.build-folder"
      case .swiftPM: "swiftpm.build-folder"
      case .rust: "cargo.build-folder"
      case .nextjs: "nextjs.build-folder"
      case .cocoapods: "cocoapods.build-folder"
      case .python: "python.build-folder"
      }
    }
  }

  public var tool: Tool
  /// The project's folder name, then the way from it to the build folder.
  public var name: String
  /// Newest date among git activity, source files and the last build. `nil`
  /// when the project couldn't be read in full.
  public var lastActive: Date?
  public var changes: NodeProject.Changes

  public init(tool: Tool, name: String, lastActive: Date?, changes: NodeProject.Changes) {
    self.tool = tool
    self.name = name
    self.lastActive = lastActive
    self.changes = changes
  }

  /// Judged as `node_modules` is: only a quiet project with nothing uncommitted
  /// is offered. Anything that couldn't be confirmed leaves the choice to a person.
  public func verdict(now: Date) -> FolderVerdict {
    let isQuiet = lastActive.map { now.timeIntervalSince($0) > NodeProject.quietAfter } ?? false
    let status: FolderVerdict.Status
    let reason: String
    switch changes {
    case .uncommitted:
      (status, reason) = (.review, String(localized: .rulesNodeProjectUncommitted))
    case .notTracked:
      (status, reason) = (.review, String(localized: .rulesNodeProjectNotTracked))
    case .unknown:
      (status, reason) = (.review, String(localized: .rulesNodeProjectUnknownChanges))
    case .none where lastActive == nil:
      (status, reason) = (.review, String(localized: .rulesNodeProjectUnreadable))
    case .none where !isQuiet:
      (status, reason) = (.review, String(localized: .rulesNodeProjectActive))
    case .none:
      (status, reason) = (.canSweep, String(localized: .rulesNodeProjectQuiet))
    }
    return FolderVerdict(
      status: status,
      owner: tool.owner,
      explanation: String(localized: .rulesBuildFolderExplanation(reason: reason)),
      ruleID: tool.ruleID
    )
  }
}
