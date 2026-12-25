import SwiftUI

/// Something that needs attention: what happened, why, and what can be done.
/// A second, quieter way out of a notice, under its message.
public struct NoticeLink {
  let title: String
  let action: () -> Void

  public init(title: String, action: @escaping () -> Void) {
    self.title = title
    self.action = action
  }
}

public struct NoticeRow<Action: View>: View {
  let title: String
  let message: String
  let systemImage: String
  let link: NoticeLink?
  let action: Action

  public init(
    title: String, message: String, systemImage: String, link: NoticeLink? = nil,
    @ViewBuilder action: () -> Action
  ) {
    self.title = title
    self.message = message
    self.systemImage = systemImage
    self.link = link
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
        if let link {
          Button(link.title, action: link.action)
            .buttonStyle(.link)
            .font(Typography.rowDetail)
        }
      }
      Spacer(minLength: Spacing.large)
      action
    }
  }
}
