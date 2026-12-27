import SwiftUI

/// One figure of a summary, in little height: a colored symbol, what it is, how
/// much and a word more. The color never says anything the words don't.
/// Cards in a row share the width.
public struct SummaryCard: View {
  let title: String
  let value: String?
  let detail: String?
  let systemImage: String
  let tint: Color

  /// Without a `value` it is still being worked out, and a placeholder keeps
  /// its room.
  public init(_ title: String, value: String?, detail: String? = nil, systemImage: String, tint: Color) {
    self.title = title
    self.value = value
    self.detail = detail
    self.systemImage = systemImage
    self.tint = tint
  }

  public var body: some View {
    HStack(spacing: Spacing.small) {
      Image(systemName: systemImage)
        .font(.title2)
        .foregroundStyle(tint)
        .frame(width: Spacing.xLarge)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 0) {
        Text(title)
          .detailStyle()
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xSmall) {
          Text(value ?? "000 GB")
            .font(Typography.headline)
            .redacted(reason: value == nil ? .placeholder : [])
          if let detail {
            Text(detail)
              .detailStyle()
          }
        }
      }
      .lineLimit(1)
      .minimumScaleFactor(0.8)
    }
    .padding(.horizontal, Spacing.small)
    .padding(.vertical, Spacing.xSmall)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: Spacing.small))
    .overlay(RoundedRectangle(cornerRadius: Spacing.small).strokeBorder(tint.opacity(0.3)))
    .help(detail ?? "")
    .accessibilityElement(children: .combine)
  }
}
