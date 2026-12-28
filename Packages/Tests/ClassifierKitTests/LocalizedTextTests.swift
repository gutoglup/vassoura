import ClassifierKit
import Testing

/// The titles come from this module's own catalog. A lookup that fails shows
/// the key.
struct LocalizedTextTests {
  @Test(arguments: [AISettings.Provider.off, .apple, .openAICompatible])
  func providerTitleIsNotTheKey(_ provider: AISettings.Provider) {
    #expect(!provider.title.hasPrefix("ai."))
    #expect(!provider.title.isEmpty)
  }
}
