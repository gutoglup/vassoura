import DesignSystem
import SwiftUI

/// Before the first scan: what the app does, and the one thing to press.
struct WelcomeView: View {
  let scanFailed: Bool
  let scan: () -> Void

  var body: some View {
    ScrollView {
      VStack(spacing: Spacing.large) {
        Text("See what takes up space on your Mac")
          .font(.title.bold())
          .multilineTextAlignment(.center)
        VStack(alignment: .leading, spacing: Spacing.medium) {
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
        if scanFailed {
          Text("The scan could not finish.")
            .foregroundStyle(Palette.review)
        }
        Button("Scan Home Folder", action: scan)
          .buttonStyle(.borderedProminent)
          .controlSize(.large)
        Text("macOS may ask for access to some folders after you start.")
          .detailStyle()
      }
      .padding(Spacing.xLarge)
      .frame(maxWidth: .infinity)
    }
    .defaultScrollAnchor(.center, for: .alignment)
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
