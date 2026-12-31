import CoreGraphics
@testable import DesignSystem
import Testing

struct TreemapLayoutTests {
  private let bounds = CGRect(x: 0, y: 0, width: 300, height: 200)

  @Test func areasAreProportionalToWeights() {
    let weights = [6.0, 3.0, 2.0, 1.0]
    let rects = TreemapLayout.layout(weights: weights, in: bounds)
    let total = weights.reduce(0, +)
    for (rect, weight) in zip(rects, weights) {
      let expected = bounds.width * bounds.height * CGFloat(weight / total)
      #expect(abs(rect.width * rect.height - expected) < 0.5)
    }
  }

  @Test func tilesStayInsideBoundsAndDoNotOverlap() {
    let rects = TreemapLayout.layout(weights: [5, 4, 3, 2, 2, 1], in: bounds)
    for rect in rects {
      #expect(bounds.contains(rect.insetBy(dx: 0.001, dy: 0.001)))
    }
    let area = rects.reduce(0) { $0 + $1.width * $1.height }
    #expect(abs(area - bounds.width * bounds.height) < 0.5)
  }

  @Test func nonPositiveWeightsGetNoArea() {
    let rects = TreemapLayout.layout(weights: [0, 2, -1], in: bounds)
    #expect(rects[0] == .zero)
    #expect(rects[2] == .zero)
    #expect(rects[1] == bounds)
  }

  @Test func keepsOrderOfInput() {
    let rects = TreemapLayout.layout(weights: [1, 9], in: bounds)
    #expect(rects[1].width * rects[1].height > rects[0].width * rects[0].height)
  }

  @Test func emptyInputGivesNoRects() {
    #expect(TreemapLayout.layout(weights: [], in: bounds).isEmpty)
  }

  @Test func sampleTreeHasEveryStatus() {
    let statuses = Set(FolderMapSample.items.map(\.status))
    #expect(statuses == Set(SweepStatus.allCases))
  }
}
