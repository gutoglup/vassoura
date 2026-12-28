import DesignSystem
import SwiftUI

/// A line above a screen's content that says something is still being read.
struct ActivityBanner: View {
  private let message: String

  init(_ message: String) {
    self.message = message
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: Spacing.small) {
        ProgressView().controlSize(.small)
        Text(message).detailStyle()
        Spacer()
      }
      .padding(.horizontal, Spacing.large)
      .padding(.vertical, Spacing.small)
      .accessibilityElement(children: .combine)
      Divider()
    }
  }
}
