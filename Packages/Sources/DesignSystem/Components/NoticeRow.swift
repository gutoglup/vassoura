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

  private var messageAndLink: AttributedString {
    var text = AttributedString(message)
    guard let link else { return text }
    var action = AttributedString(link.title)
    // Never opened: the handler above runs the action instead.
    action.link = URL(string: "vassoura:notice")
    action.underlineStyle = .single
    text += " "
    text += action
    return text
  }

  public var body: some View {
    HStack(spacing: Spacing.medium) {
      Image(systemName: systemImage)
        .font(.title2)
        .foregroundStyle(Palette.review)
      VStack(alignment: .leading, spacing: Spacing.xSmall / 2) {
        Text(title)
          .font(Typography.rowTitle)
        Text(messageAndLink)
          .detailStyle()
          .fixedSize(horizontal: false, vertical: true)
          .tint(Palette.accentText)
          .environment(\.openURL, OpenURLAction { _ in
            link?.action()
            return .handled
          })
      }
      Spacer(minLength: Spacing.large)
      action
    }
  }
}
