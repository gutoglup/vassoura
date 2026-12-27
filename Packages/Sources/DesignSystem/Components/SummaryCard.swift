import SwiftUI

/// One figure of a summary: what it is, how much and, below, a word more.
/// Cards in a row share the width and the height.
public struct SummaryCard: View {
  let title: String
  let value: String?
  let detail: String?

  /// Without a `value` it is still being worked out, and a placeholder keeps
  /// its room.
  public init(_ title: String, value: String?, detail: String? = nil) {
    self.title = title
    self.value = value
    self.detail = detail
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xSmall) {
      Text(title)
        .detailStyle()
      Text(value ?? "000 GB")
        .font(Typography.headline)
        .redacted(reason: value == nil ? .placeholder : [])
      if let detail {
        Text(detail)
          .detailStyle()
          .lineLimit(2)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(Spacing.medium)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Palette.rowBackground, in: RoundedRectangle(cornerRadius: Spacing.small))
    .overlay(RoundedRectangle(cornerRadius: Spacing.small).strokeBorder(Palette.separator))
    .accessibilityElement(children: .combine)
  }
}
