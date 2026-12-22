import Dependencies
import DependenciesMacros
import Foundation

/// What the rules say about a folder.
public struct FolderVerdict: Equatable, Sendable {
  public enum Status: Equatable, Sendable {
    case canSweep
    case review
    case protected
  }

  public var status: Status
  public var owner: String?
  public var explanation: String
  /// The official way to clean it, when the owning tool has one.
  public var command: String?
  public var ruleID: String?

  public init(
    status: Status, owner: String? = nil, explanation: String, command: String? = nil, ruleID: String? = nil
  ) {
    self.status = status
    self.owner = owner
    self.explanation = explanation
    self.command = command
    self.ruleID = ruleID
  }

  /// No rule knows the folder, so a person has to look.
  public static let unrecognized = Self(
    status: .review,
    explanation: "No rule recognizes this folder yet. Look inside before removing anything."
  )
}

/// Recognizes known folders (Xcode, simulators, npm, Gradle, CI runners…)
/// from declarative rules, without any AI.
@DependencyClient
public struct RulesClient: Sendable {
  public var verdict: @Sendable (_ folder: URL) -> FolderVerdict = { _ in .unrecognized }
}

extension RulesClient: DependencyKey {
  public static var liveValue: Self {
    let engine = RuleEngine.builtIn(home: FileManager.default.homeDirectoryForCurrentUser)
    return Self(verdict: { engine.verdict(for: $0) })
  }

  public static var previewValue: Self { liveValue }
  public static let testValue = Self()
}

extension DependencyValues {
  public var rules: RulesClient {
    get { self[RulesClient.self] }
    set { self[RulesClient.self] = newValue }
  }
}
