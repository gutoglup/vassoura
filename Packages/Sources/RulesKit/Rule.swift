/// A `Resources/rules-*.json` file.
struct RuleFile: Decodable {
  /// Changes when the format of the files does.
  static let version = 1

  let version: Int
  let rules: [Rule]
}

/// One known folder. The built-in set lives in `Resources/rules-*.json`.
struct Rule: Decodable, Equatable, Sendable {
  enum Kind: String, Decodable, Sendable {
    case cache, build, log, model, userData
  }

  enum Risk: String, Decodable, Sendable {
    /// Recreated automatically: offered already selected.
    case safe
    /// Has a cost or may be in use: a person decides.
    case manual
    /// Never offered, and neither is anything inside it.
    case never
  }

  /// Paths the rule must and must not match, checked by the tests.
  struct Examples: Decodable, Equatable, Sendable {
    let matching: [String]
    let other: [String]
  }

  let id: String
  let owner: String
  let kind: Kind
  let risk: Risk
  /// `~/…` is inside the home folder, `/…` is absolute, `**/…` is anywhere.
  /// `*` matches within a single folder name.
  let paths: [String]
  /// What it is and how it comes back.
  let explanation: String
  var command: String?
  var examples: Examples?
}
