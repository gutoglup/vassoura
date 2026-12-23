import SwiftUI

/// A large value with what it means above it. Takes an equal share of a row.
public struct StatFigure: View {
  let title: String
  let value: String

  public init(_ title: String, value: String) {
    self.title = title
    self.value = value
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xSmall) {
      Text(title)
        .detailStyle()
      Text(value)
        .font(Typography.headline)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}
