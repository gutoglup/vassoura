import SwiftUI

/// The strip at the bottom of a screen, below a separator.
public struct BottomBar<Content: View>: View {
  let verticalPadding: CGFloat
  let content: Content

  public init(verticalPadding: CGFloat = Spacing.large, @ViewBuilder content: () -> Content) {
    self.verticalPadding = verticalPadding
    self.content = content()
  }

  public var body: some View {
    VStack(spacing: 0) {
      Divider()
      HStack {
        content
      }
      .padding(.horizontal, Spacing.large)
      .padding(.vertical, verticalPadding)
    }
  }
}
