import DesignSystem
import SwiftUI

/// Before the first scan: what the app does, and the one thing to press.
struct WelcomeView: View {
  let scanFailed: Bool
  let isBroomHeld: Bool
  let scan: () -> Void
  let setUpAI: () -> Void

  var body: some View {
    // The board's sizes and spacing where they fit; a tighter layout in a small window.
    ViewThatFits(in: .vertical) {
      content(.board)
      content(.compact)
      ScrollView { content(.compact) }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private struct Metrics {
    var broom: CGFloat
    /// Under the drawing, whose own frame already leaves some room.
    var afterBroom: CGFloat
    var section: CGFloat
    var row: CGFloat
    var footnote: CGFloat
    var title: Font

    static let board = Metrics(
      broom: 196, afterBroom: Spacing.large, section: Spacing.xLarge + Spacing.small,
      row: Spacing.large, footnote: Spacing.medium, title: .largeTitle.bold()
    )
    static let compact = Metrics(
      broom: 110, afterBroom: Spacing.small, section: Spacing.medium,
      row: Spacing.small, footnote: Spacing.medium, title: .title.bold()
    )
  }

  private func content(_ metrics: Metrics) -> some View {
    VStack(spacing: 0) {
      BroomView(.idle, size: metrics.broom, held: isBroomHeld)
        .padding(.bottom, metrics.afterBroom)
      Text(.firstRunWelcomeTitle)
        .font(metrics.title)
        .multilineTextAlignment(.center)
        .padding(.bottom, metrics.section)
      VStack(alignment: .leading, spacing: metrics.row) {
        point(
          "folder", String(localized: .firstRunWelcomeFindTitle),
          String(localized: .firstRunWelcomeFindDetail)
        )
        point(
          "checkmark.circle.fill", String(localized: .firstRunWelcomeSweepTitle),
          String(localized: .firstRunWelcomeSweepDetail)
        )
        point(
          "lock.fill", String(localized: .firstRunWelcomeDecideTitle),
          String(localized: .firstRunWelcomeDecideDetail)
        )
      }
      .padding(.bottom, metrics.section)
      if scanFailed {
        Text(.firstRunWelcomeScanFailed)
          .foregroundStyle(Palette.review)
          .padding(.bottom, Spacing.small)
      }
      Button(.firstRunWelcomeScanButton, action: scan)
        .primaryButton()
        .controlSize(.large)
        .padding(.bottom, Spacing.small)
      Button(.firstRunWelcomeAiButton, action: setUpAI)
        .buttonStyle(.link)
        .padding(.bottom, metrics.footnote)
      Text(.firstRunWelcomeAccessDetail)
        .detailStyle()
    }
    .padding(Spacing.large)
  }

  private func point(_ systemImage: String, _ title: String, _ detail: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
      Image(systemName: systemImage)
        .foregroundStyle(Palette.secondaryText)
        .frame(width: Spacing.xLarge)
        .accessibilityHidden(true)
      VStack(alignment: .leading) {
        Text(title).font(Typography.rowTitle)
        Text(detail).detailStyle()
      }
    }
  }
}
