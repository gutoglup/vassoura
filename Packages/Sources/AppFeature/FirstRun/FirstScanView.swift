import DesignSystem
import SwiftUI

/// The first scan, which has no earlier result to show meanwhile.
struct FirstScanView: View {
  let folders: Int
  let cancel: () -> Void

  var body: some View {
    ViewThatFits(in: .vertical) {
      content(disc: 204)
      content(disc: 140)
    }
  }

  /// The spacing is the board's.
  private func content(disc: CGFloat) -> some View {
    VStack(spacing: 0) {
      BroomView(.sweeping, size: disc)
        .padding(.bottom, Spacing.xLarge)
      Text(.firstRunScanTitle)
        .font(.title2.bold())
        .padding(.bottom, Spacing.medium)
      Text(.firstRunScanFolders(count: folders))
        .monospacedDigit()
        .padding(.bottom, Spacing.large + Spacing.xSmall)
      // Indeterminate: how many folders there are isn't known beforehand.
      ProgressView()
        .progressViewStyle(.linear)
        .frame(width: 280)
        .padding(.bottom, Spacing.large + Spacing.xSmall)
      Text(.firstRunScanDetail)
        .detailStyle()
        .padding(.bottom, Spacing.xLarge)
      Button(.firstRunScanCancelButton, action: cancel)
    }
    .padding(Spacing.large)
  }
}
