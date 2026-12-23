import SwiftUI

/// Something that needs attention: what happened, why, and what can be done.
public struct NoticeRow<Action: View>: View {
  let title: String
  let message: String
  let systemImage: String
  let action: Action

  public init(title: String, message: String, systemImage: String, @ViewBuilder action: () -> Action) {
    self.title = title
    self.message = message
    self.systemImage = systemImage
    self.action = action()
  }

  public var body: some View {
    HStack(spacing: Spacing.medium) {
      Image(systemName: systemImage)
        .font(.title2)
        .foregroundStyle(Palette.review)
      VStack(alignment: .leading, spacing: Spacing.xSmall / 2) {
        Text(title)
          .font(Typography.rowTitle)
        Text(message)
          .detailStyle()
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: Spacing.large)
      action
    }
  }
}
