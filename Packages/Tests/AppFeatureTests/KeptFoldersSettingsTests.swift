import Foundation
import Testing

@testable import AppFeature

struct KeptFoldersSettingsTests {
  @Test func displayPathDropsTheTrailingSlashOfADirectory() {
    let folder = URL(filePath: "/tmp/sample-home/Projects/ios-demo", directoryHint: .isDirectory)

    #expect(KeptFoldersSection.displayPath(folder) == "/tmp/sample-home/Projects/ios-demo")
  }

  @Test func displayPathKeepsAPathWithoutASlash() {
    let folder = URL(filePath: "/tmp/sample-home/Projects/ios-demo", directoryHint: .notDirectory)

    #expect(KeptFoldersSection.displayPath(folder) == "/tmp/sample-home/Projects/ios-demo")
  }

  @Test func displayPathOfTheRootStaysSlash() {
    #expect(KeptFoldersSection.displayPath(URL(filePath: "/", directoryHint: .isDirectory)) == "/")
  }

  @Test func aKeptFolderThatIsGoneIsMissingAndOneOnDiskIsNot() throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: "kept-missing-\(UUID().uuidString)", directoryHint: .isDirectory)
    let present = root.appending(path: "ios-demo", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: present, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    #expect(!KeptFoldersSection.isMissing(present))
    #expect(KeptFoldersSection.isMissing(root.appending(path: "gone", directoryHint: .isDirectory)))
  }

  /// The Sweep line is a plural: "1 folder kept by you" and "2 folders kept by you".
  /// Swift picks the form from the catalog, so this checks the English catalog has both forms.
  @Test func sweepKeptSummaryHasSingularAndPluralEnglishForms() throws {
    let url = URL(filePath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Sources/AppFeature/Resources/Localizable.xcstrings")
    let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
    let english = try #require(catalog.strings["sweep.kept.summary"]?.localizations["en"])
    let plural = try #require(english.variations?["plural"])

    #expect(plural["one"]?.stringUnit?.value == "%(count)lld folder kept by you")
    #expect(plural["other"]?.stringUnit?.value == "%(count)lld folders kept by you")
  }

  private struct Catalog: Decodable {
    let strings: [String: Entry]
  }

  private struct Entry: Decodable {
    let localizations: [String: Localization]
  }

  private struct Localization: Decodable {
    let stringUnit: Unit?
    let variations: [String: [String: Localization]]?
  }

  private struct Unit: Decodable {
    let value: String
  }
}
