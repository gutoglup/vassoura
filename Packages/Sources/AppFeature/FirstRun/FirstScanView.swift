import DesignSystem
import SwiftUI

/// The first scan, which has no earlier result to show meanwhile.
struct FirstScanView: View {
  let folders: Int
  let cancel: () -> Void

  var body: some View {
    VStack(spacing: Spacing.medium) {
      Text("Scanning your home folder")
        .font(.title2.bold())
      Text("\(folders) folders read")
        .monospacedDigit()
      // Indeterminate: how many folders there are isn't known beforehand.
      ProgressView()
        .progressViewStyle(.linear)
        .frame(width: 280)
      Text("This can take a few minutes. You can keep using your Mac.")
        .detailStyle()
      Button("Cancel", action: cancel)
    }
    .padding(Spacing.xLarge)
  }
}
