import Foundation

/// Matches folders against rules. A folder takes the rule of its nearest
/// recognized ancestor (or itself), and a `never` rule anywhere above wins.
struct RuleEngine: Sendable {
  let rules: [Rule]
  let home: URL

  static func builtInRules() throws -> [Rule] {
    guard let file = Bundle.module.url(forResource: "rules", withExtension: "json") else {
      throw CocoaError(.fileNoSuchFile)
    }
    return try JSONDecoder().decode([Rule].self, from: Data(contentsOf: file))
  }

  static func builtIn(home: URL) -> Self {
    do {
      return Self(rules: try builtInRules(), home: home)
    } catch {
      // Without rules everything is "Review", which starts unselected.
      assertionFailure("The built-in rules can't be read: \(error)")
      return Self(rules: [], home: home)
    }
  }

  func verdict(for folder: URL) -> FolderVerdict {
    var names = Self.components(folder)
    var nearest: Rule?
    var forbidding: Rule?
    while !names.isEmpty {
      if let rule = rules.first(where: { matches($0, names) }) {
        if rule.risk == .never { forbidding = rule }
        nearest = nearest ?? rule
      }
      names.removeLast()
    }
    guard let rule = forbidding ?? nearest else { return .unrecognized }
    return FolderVerdict(
      status: status(rule.risk),
      owner: rule.owner,
      explanation: rule.explanation,
      command: rule.command,
      ruleID: rule.id
    )
  }

  private func status(_ risk: Rule.Risk) -> FolderVerdict.Status {
    switch risk {
    case .safe: .canSweep
    case .manual: .review
    case .never: .protected
    }
  }

  private func matches(_ rule: Rule, _ names: [String]) -> Bool {
    // The default file system ignores case. Protection must too; offering to
    // sweep stays strict.
    let flags = rule.risk == .never ? FNM_CASEFOLD : 0
    return rule.paths.contains { path in
      var pattern = path.split(separator: "/").map(String.init)
      let anywhere = pattern.first == "**"
      if anywhere {
        pattern.removeFirst()
      } else if pattern.first == "~" {
        pattern = Self.components(home) + pattern.dropFirst()
      }
      guard anywhere ? names.count >= pattern.count : names.count == pattern.count else { return false }
      return zip(pattern, names.suffix(pattern.count)).allSatisfy { fnmatch($0, $1, flags) == 0 }
    }
  }

  private static func components(_ url: URL) -> [String] {
    url.standardizedFileURL.pathComponents.filter { $0 != "/" }
  }
}
