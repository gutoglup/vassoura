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
      Text("See what takes up space on your Mac")
        .font(metrics.title)
        .multilineTextAlignment(.center)
        .padding(.bottom, metrics.section)
      VStack(alignment: .leading, spacing: metrics.row) {
        point(
          "folder", String(localized: "Finds the biggest folders"),
          String(localized: "Reads your home folder and sorts it by size.")
        )
        point(
          "checkmark.circle.fill", String(localized: "Points out what can be swept"),
          String(localized: "Caches, build folders, old node_modules.")
        )
        point(
          "lock.fill", String(localized: "Leaves the decision to you"),
          String(localized: "Nothing is removed without your review.")
        )
      }
      .padding(.bottom, metrics.section)
      if scanFailed {
        Text("The scan could not finish.")
          .foregroundStyle(Palette.review)
          .padding(.bottom, Spacing.small)
      }
      Button("Scan Home Folder", action: scan)
        .primaryButton()
        .controlSize(.large)
        .padding(.bottom, Spacing.small)
      Button("Set Up AI (Optional)", action: setUpAI)
        .buttonStyle(.link)
        .padding(.bottom, metrics.footnote)
      Text("macOS may ask for access to some folders after you start.")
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
