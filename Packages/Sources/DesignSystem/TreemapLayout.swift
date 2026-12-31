import CoreGraphics

/// Divides a rectangle among weighted items so that each area is proportional to its weight.
///
/// Prototype: it splits the largest items in halves, alternating direction. It
/// keeps no aspect-ratio rule, so long thin tiles are possible.
public enum TreemapLayout {
  /// Returns one rectangle per weight, in the same order. Weights that are not
  /// positive get `.zero`.
  public static func layout(weights: [Double], in bounds: CGRect) -> [CGRect] {
    var result = Array(repeating: CGRect.zero, count: weights.count)
    let indices = weights.indices
      .filter { weights[$0] > 0 }
      .sorted { weights[$0] > weights[$1] }
    place(indices[...], weights: weights, in: bounds, into: &result)
    return result
  }

  private static func place(
    _ indices: ArraySlice<Int>,
    weights: [Double],
    in rect: CGRect,
    into result: inout [CGRect]
  ) {
    guard let only = indices.first else { return }
    if indices.count == 1 {
      result[only] = rect
      return
    }

    let total = indices.reduce(0.0) { $0 + weights[$1] }
    // The first half: the items up to where the running sum reaches half the total.
    var running = 0.0
    var split = indices.startIndex + 1
    for position in indices.indices {
      running += weights[indices[position]]
      if running >= total / 2 {
        split = min(max(position + 1, indices.startIndex + 1), indices.endIndex - 1)
        break
      }
    }

    let head = indices[indices.startIndex..<split]
    let tail = indices[split..<indices.endIndex]
    let headWeight = head.reduce(0.0) { $0 + weights[$1] }
    let fraction = CGFloat(headWeight / total)

    if rect.width >= rect.height {
      let width = rect.width * fraction
      let left = CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height)
      let right = CGRect(x: rect.minX + width, y: rect.minY, width: rect.width - width, height: rect.height)
      place(head, weights: weights, in: left, into: &result)
      place(tail, weights: weights, in: right, into: &result)
    } else {
      let height = rect.height * fraction
      let top = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: height)
      let bottom = CGRect(x: rect.minX, y: rect.minY + height, width: rect.width, height: rect.height - height)
      place(head, weights: weights, in: top, into: &result)
      place(tail, weights: weights, in: bottom, into: &result)
    }
  }
}
