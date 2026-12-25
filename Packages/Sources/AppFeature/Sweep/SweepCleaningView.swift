import CleanKit
import ComposableArchitecture
import DesignSystem
import SwiftUI

struct SweepCleaningView: View {
  let store: StoreOf<SweepFeature>
  let run: SweepFeature.Run

  var body: some View {
    VStack(spacing: Spacing.medium) {
      if run.showsMotion {
        BroomView(.sweeping, size: 96)
      }
      Text("Cleaning \(min(run.done + 1, run.batch.count)) of \(run.batch.count)")
        .font(Typography.headline)
      if let current = run.current {
        Text("\(current.item.name), \(size(current.item.sizeInBytes))")
        if current.method == .officialCommand, let command = current.item.command {
          Text("Running \(command.line)")
            .detailStyle()
        }
      }
      ProgressView(value: Double(run.done), total: Double(max(run.batch.count, 1)))
        .frame(width: 320)
      Text("\(size(run.freedBytes)) freed · \(size(run.trashedBytes)) in the Trash")
      Button(run.isStopping ? "Stopping…" : "Stop") { store.send(.stopTapped) }
        .disabled(run.isStopping)
      Text("Stopping lets the current item finish first.")
        .detailStyle()
    }
    .padding(Spacing.xLarge)
  }
}
