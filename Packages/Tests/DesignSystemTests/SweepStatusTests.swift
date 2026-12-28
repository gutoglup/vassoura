import DesignSystem
import Testing

@Suite("SweepStatus")
struct SweepStatusTests {
  @Test func everyStatusHasATitleAndAnIcon() {
    for status in SweepStatus.allCases {
      #expect(!status.title.isEmpty)
      // A lookup that fails shows the key.
      #expect(!status.title.hasPrefix("sweepStatus."))
      #expect(!status.systemImage.isEmpty)
    }
  }

  @Test func titlesAreDistinct() {
    let titles = Set(SweepStatus.allCases.map(\.title))
    #expect(titles.count == SweepStatus.allCases.count)
  }
}
