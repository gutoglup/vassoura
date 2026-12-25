import Foundation
import Testing

private struct Entry: Decodable {
  let localizations: [String: Localization]
}

private struct Localization: Decodable {
  let stringUnit: Unit
}

private struct Unit: Decodable {
  let state: String
  let value: String
}

/// The app has one string catalog, read from the main bundle by every module.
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

  /// The arguments a format takes, by position: `%2$@` is the second.
  private static func arguments(_ format: String) -> [Int: String] {
    var result: [Int: String] = [:]
    for (index, match) in format.matches(of: /%(?:(\d+)\$)?(@|lld|d)/).enumerated() {
      result[match.1.flatMap { Int($0) } ?? index + 1] = String(match.2)
    }
    return result
  }

  @Test func everyStringIsTranslatedWithTheSameArguments() throws {
    let catalog = try Self.load(Catalog.self, "App/Localizable.xcstrings")
    for (key, entry) in catalog.strings {
      let portuguese = entry.localizations["pt-BR"]?.stringUnit
      #expect(portuguese?.state == "translated", "\(key)")
      #expect(Self.arguments(portuguese?.value ?? "") == Self.arguments(key), "\(key)")
    }
  }

  @Test func everyRuleExplanationIsInTheCatalog() throws {
    let catalog = try Self.load(Catalog.self, "App/Localizable.xcstrings")
    let resources = "Packages/Sources/RulesKit/Resources"
    let files = try FileManager.default.contentsOfDirectory(atPath: Self.repository.appending(path: resources).path())
    for file in files where file.hasPrefix("rules-") {
      for rule in try Self.load(Rules.self, "\(resources)/\(file)").rules {
        #expect(catalog.strings[rule.explanation] != nil, "\(rule.explanation)")
      }
    }
  }
}
