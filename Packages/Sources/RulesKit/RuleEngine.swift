import Foundation

/// Matches folders against rules. A folder takes the rule of its nearest
/// recognized ancestor (or itself), and a `never` rule anywhere above wins.
struct RuleEngine: Sendable {
  /// A rule with its patterns already split into folder names.
  private struct Compiled: Sendable {
    let rule: Rule
    let patterns: [(names: [String], anywhere: Bool)]
  }

  private let rules: [Compiled]

  /// Patterns are prepared once: a search asks about every folder on the disk.
  init(rules: [Rule], home: URL) {
    let homeNames = Self.components(home)
    self.rules = rules.map { rule in
      Compiled(
        rule: rule,
        patterns: rule.paths.map { path in
          var names = path.split(separator: "/").map(String.init)
          let anywhere = names.first == "**"
          if anywhere {
            names.removeFirst()
          } else if names.first == "~" {
            names = homeNames + names.dropFirst()
          }
          return (names, anywhere)
        }
      )
    }
  }

  /// Where the explanations the rules name by key are.
  static var textBundle: Bundle { .module }

  static func builtInRules() throws -> [Rule] {
    let files = Bundle.module.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
    let ruleFiles = files.filter { $0.lastPathComponent.hasPrefix("rules-") }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
    guard !ruleFiles.isEmpty else { throw CocoaError(.fileNoSuchFile) }
    return try ruleFiles.flatMap { try rules(in: Data(contentsOf: $0)) }
  }

  static func rules(in data: Data) throws -> [Rule] {
    let file = try JSONDecoder().decode(RuleFile.self, from: data)
    guard file.version == RuleFile.version else { throw CocoaError(.fileReadUnknown) }
    return file.rules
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
    var isUserData = false
    while !names.isEmpty {
      if let rule = rules.first(where: { matches($0, names) })?.rule {
        if rule.risk == .never { forbidding = rule }
        nearest = nearest ?? rule
        isUserData = isUserData || rule.kind == .userData
      }
      names.removeLast()
    }
    guard let rule = forbidding ?? nearest else { return .unrecognized }
    return FolderVerdict(
      status: status(rule.risk),
      owner: localizedOwner(rule.owner),
      explanation: String(localized: String.LocalizationValue(rule.explanation), bundle: Self.textBundle),
      command: rule.command,
      ruleID: rule.id,
      isUserData: isUserData
    )
  }

  /// Most owners are product names. These two are words.
  private func localizedOwner(_ owner: String) -> String {
    switch owner {
    case "You": String(localized: .rulesOwnerYou)
    case "Photos": String(localized: .rulesOwnerPhotos)
    default: owner
    }
  }

  private func status(_ risk: Rule.Risk) -> FolderVerdict.Status {
    switch risk {
    case .safe: .canSweep
    case .manual: .review
    case .never: .protected
    }
  }

  private func matches(_ compiled: Compiled, _ names: [String]) -> Bool {
    // The default file system ignores case. Protection must too; offering to
    // sweep stays strict.
    let flags = compiled.rule.risk == .never ? FNM_CASEFOLD : 0
    return compiled.patterns.contains { pattern, anywhere in
      guard anywhere ? names.count >= pattern.count : names.count == pattern.count else { return false }
      // Compare from the folder itself upwards: most patterns fail at once.
      return zip(pattern.reversed(), names.reversed()).allSatisfy { fnmatch($0, $1, flags) == 0 }
    }
  }

  private static func components(_ url: URL) -> [String] {
    url.standardizedFileURL.pathComponents.filter { $0 != "/" }
  }
}
