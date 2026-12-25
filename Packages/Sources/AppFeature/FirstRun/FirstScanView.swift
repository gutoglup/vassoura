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
      Text("Scanning your home folder")
        .font(.title2.bold())
        .padding(.bottom, Spacing.medium)
      Text("\(folders) folders read")
        .monospacedDigit()
        .padding(.bottom, Spacing.large + Spacing.xSmall)
      // Indeterminate: how many folders there are isn't known beforehand.
      ProgressView()
        .progressViewStyle(.linear)
        .frame(width: 280)
        .tint(.blue)
        .padding(.bottom, Spacing.large + Spacing.xSmall)
      Text("This can take a few minutes. You can keep using your Mac.")
        .detailStyle()
        .padding(.bottom, Spacing.xLarge)
      Button("Cancel", action: cancel)
        .tint(Palette.neutralButton)
    }
    .padding(Spacing.large)
  }
}
