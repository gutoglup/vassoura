import Dependencies
import DependenciesMacros
import Foundation

/// Recognizes known folders (Xcode, simulators, npm, Gradle, CI runners…)
/// from declarative rule files, without any AI.
///
/// Phase 1 adds the rule format, the rule engine and the first rule set.
public struct FolderVerdict: Equatable, Sendable {
  public enum Status: Equatable, Sendable {
    case canSweep
    case review
    case protected
  }

  public var status: Status
  public var owner: String?
  public var explanation: String

  public init(status: Status, owner: String? = nil, explanation: String) {
    self.status = status
    self.owner = owner
    self.explanation = explanation
  }

  /// No rule knows the folder, so a person has to look.
  public static let unrecognized = Self(
    status: .review,
    explanation: "No rule recognizes this folder yet. Look inside before removing anything."
  )
}

@DependencyClient
public struct RulesClient: Sendable {
  public var verdict: @Sendable (_ folder: URL) -> FolderVerdict = { _ in .unrecognized }
}

extension RulesClient: DependencyKey {
  // Until the rule engine exists, nothing is recognized.
  public static let liveValue = Self(verdict: { _ in .unrecognized })
  public static let previewValue = liveValue
  public static let testValue = Self()
}

extension DependencyValues {
  public var rules: RulesClient {
    get { self[RulesClient.self] }
    set { self[RulesClient.self] = newValue }
  }
}
