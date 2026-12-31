import Foundation
import Testing

private struct Entry: Decodable {
  let comment: String?
  let localizations: [String: Localization]
}

/// One value, or the forms of a plural.
private struct Localization: Decodable {
  let stringUnit: Unit?
  let variations: [String: [String: Localization]]?

  var units: [Unit] {
    (stringUnit.map { [$0] } ?? []) + (variations ?? [:]).values.flatMap(\.values).flatMap(\.units)
  }
}

private struct Unit: Decodable {
  let state: String
  let value: String
}

/// The app's catalog is read from the main bundle. Each module has its own,
/// beside its code.
struct LocalizationTests {
  private struct Catalog: Decodable {
    let strings: [String: Entry]
  }

  private struct Rules: Decodable {
    let rules: [Rule]
  }

  private struct Rule: Decodable {
    let explanation: String
  }

  private static let repository = URL(filePath: #filePath).appending(path: "../../../..").standardizedFileURL

  private static func load<Value: Decodable>(_ type: Value.Type, _ path: String) throws -> Value {
    try JSONDecoder().decode(type, from: Data(contentsOf: repository.appending(path: path)))
  }

  /// `feature.screen.element`.
  private static func isSemantic(_ key: String) -> Bool {
    key.wholeMatch(of: /[a-z][A-Za-z0-9]*(\.[a-z][A-Za-z0-9]*)+/) != nil
  }

  /// The arguments a format takes, by name or by position: `%2$@` is the second.
  private static func arguments(_ format: String) -> [String: String] {
    var result: [String: String] = [:]
    let pattern = /%(?:(\d+)\$)?(?:\((\w+)\))?(@|lld|d|lf|f)/
    for (index, match) in format.matches(of: pattern).enumerated() {
      result[(match.2 ?? match.1).map(String.init) ?? String(index + 1)] = String(match.3)
    }
    return result
  }

  /// The catalogs of the modules, by their path in the repository.
  private static func moduleCatalogs() throws -> [String] {
    let sources = "Packages/Sources"
    let files = FileManager.default
    return try files.contentsOfDirectory(atPath: repository.appending(path: sources).path())
      .map { "\(sources)/\($0)/Resources/Localizable.xcstrings" }
      .filter { files.fileExists(atPath: repository.appending(path: $0).path()) }
  }

  @Test func everyKeyIsSemanticAndTranslated() throws {
    let modules = try Self.moduleCatalogs()
    #expect(!modules.isEmpty)
    for path in ["App/Localizable.xcstrings"] + modules {
      for (key, entry) in try Self.load(Catalog.self, path).strings {
        #expect(Self.isSemantic(key), "\(path): \(key)")
        #expect(entry.comment?.isEmpty == false, "\(key)")
        var taken: [[String: String]] = []
        for language in ["de", "en", "es", "fr", "ja", "pt-BR"] {
          let units = entry.localizations[language]?.units ?? []
          #expect(!units.isEmpty, "\(language): \(key)")
          #expect(units.allSatisfy { $0.state == "translated" && !$0.value.isEmpty }, "\(language): \(key)")
          // A plural form may leave the number out, so all the forms count together.
          taken.append(units.reduce(into: [:]) { $0.merge(Self.arguments($1.value)) { first, _ in first } })
        }
        #expect(taken.allSatisfy { $0 == taken.first }, "\(key)")
      }
    }
  }

  /// Xcode drops the names when it builds the catalog, so the values go in the order of the English.
  @Test func argumentsKeepTheOrderOfEnglish() throws {
    for path in try ["App/Localizable.xcstrings"] + Self.moduleCatalogs() {
      for (key, entry) in try Self.load(Catalog.self, path).strings {
        // A plural's "one" form may have no placeholder, so take the first form that has one.
        let names = entry.localizations.mapValues { localization in
          localization.units
            .map { $0.value.matches(of: /%\((\w+)\)/).map { String($0.1) } }
            .first { !$0.isEmpty } ?? []
        }
        for (language, order) in names {
          #expect(order == names["en"], "\(language): \(key)")
        }
      }
    }
  }

  @Test func everyRuleExplanationIsInTheCatalog() throws {
    let catalog = try Self.load(Catalog.self, "Packages/Sources/RulesKit/Resources/Localizable.xcstrings")
    let resources = "Packages/Sources/RulesKit/Resources"
    let files = try FileManager.default.contentsOfDirectory(atPath: Self.repository.appending(path: resources).path())
    for file in files where file.hasPrefix("rules-") {
      for rule in try Self.load(Rules.self, "\(resources)/\(file)").rules {
        #expect(catalog.strings[rule.explanation] != nil, "\(rule.explanation)")
      }
    }
  }
}
