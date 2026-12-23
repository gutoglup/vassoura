/// One known folder. The built-in set lives in `Resources/rules.json`.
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
}
