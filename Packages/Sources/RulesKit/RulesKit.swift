import Dependencies
import DependenciesMacros
import Foundation
import LogKit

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
  /// The folder, or one above it, is marked as the person's data.
  public var isUserData: Bool

  public init(
    status: Status, owner: String? = nil, explanation: String, command: String? = nil, ruleID: String? = nil,
    isUserData: Bool = false
  ) {
    self.status = status
    self.owner = owner
    self.explanation = explanation
    self.command = command
    self.ruleID = ruleID
    self.isUserData = isUserData
  }

  /// No rule knows the folder, so a person has to look.
  public static let unrecognized = Self(
    status: .review,
    explanation: String(localized: .rulesUnrecognizedExplanation)
  )
}

/// Where the rules say the person's data lives.
public enum UserData {
  public static func folders(home: URL) -> [URL] {
    var rules: [Rule] = []
    do {
      rules = try RuleEngine.builtInRules()
    } catch {
      ModuleLog.rules.failure("The built-in rules couldn't be loaded", error)
    }
    return rules.filter { $0.kind == .userData || $0.risk == .never }.flatMap(\.paths).compactMap { path in
      if path.hasPrefix("~/") { return home.appending(path: String(path.dropFirst(2))) }
      return path.hasPrefix("/") ? URL(filePath: path) : nil
    }
  }
}

/// Recognizes known folders (Xcode, simulators, npm, Gradle, CI runners…)
/// from declarative rules, without any AI.
@DependencyClient
public struct RulesClient: Sendable {
  public var verdict: @Sendable (_ folder: URL) -> FolderVerdict = { _ in .unrecognized }
}

extension RulesClient: DependencyKey {
  public static var liveValue: Self {
    let engine = RuleEngine.builtIn(home: HomeFolder.real)
    let heuristics = OwnerHeuristics.live()
    return Self(verdict: { heuristics.hint(for: $0, engine.verdict(for: $0)) })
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
