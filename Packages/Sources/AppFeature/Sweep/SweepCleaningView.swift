import CleanKit
import ComposableArchitecture
import DesignSystem
import SwiftUI

struct SweepCleaningView: View {
  let store: StoreOf<SweepFeature>
  let run: SweepFeature.Run

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(spacing: Spacing.medium) {
      if run.showsMotion {
        BroomView(.sweeping, size: 96)
      }
      Text(.sweepCleaningProgress(current: min(run.done + 1, run.batch.count), total: run.batch.count))
        .font(Typography.headline)
      if let current = run.current {
        Text(.sweepCleaningItem(name: current.item.name, size: size(current.item.sizeInBytes)))
        if current.method == .officialCommand, let command = current.item.command {
          Text(.sweepCleaningRunning(command: command.line))
            .detailStyle()
        }
        activity
      }
      ProgressView(value: Double(run.done), total: Double(max(run.batch.count, 1)))
        .frame(width: 320)
      Text(.sweepCleaningTotals(freed: size(run.freedBytes), trashed: size(run.trashedBytes)))
      Button(run.isStopping ? .sweepCleaningStopping : .sweepCleaningStopButton) { store.send(.stopTapped) }
        .disabled(run.isStopping)
      Text(run.current?.method == .officialCommand ? .sweepCleaningStopCommandDetail : .sweepCleaningStopDetail)
        .detailStyle()
    }
    .padding(Spacing.xLarge)
  }

  /// Shown whatever the method. With Reduce Motion, the time alone says the
  /// cleanup is at work.
  private var activity: some View {
    HStack(spacing: Spacing.small) {
      if !reduceMotion {
        ProgressView().controlSize(.small)
      }
      TimelineView(.periodic(from: run.currentStarted, by: 1)) { context in
        Text(.sweepCleaningElapsed(time: run.elapsed(at: context.date)))
          .monospacedDigit()
          .detailStyle()
      }
    }
    .accessibilityElement(children: .combine)
  }
}
