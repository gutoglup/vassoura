import SwiftUI

/// The headline of a screen or sheet, with one line of context under it.
public struct Heading: View {
  let title: String
  let subtitle: String

  public init(_ title: String, subtitle: String) {
    self.title = title
    self.subtitle = subtitle
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xSmall) {
      Text(title)
        .font(Typography.headline)
      Text(subtitle)
        .detailStyle()
    }
  }
}
