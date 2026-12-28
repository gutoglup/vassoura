import Testing

@testable import AppFeature

/// The number of items is one entry with plural forms.
struct ItemCountTests {
  @Test func saysTheNumberWithTheRightForm() {
    let texts = [0, 1, 2].map(itemCount)
    for (count, text) in texts.enumerated() {
      #expect(text.contains("\(count)"), "\(text)")
      // A lookup that fails shows the key.
      #expect(!text.hasPrefix("sweep."))
    }
    // One item is not worded as two are.
    #expect(texts[1].drop { $0 != " " } != texts[2].drop { $0 != " " })
    #expect(texts[0].drop { $0 != " " } == texts[2].drop { $0 != " " })
  }
}
