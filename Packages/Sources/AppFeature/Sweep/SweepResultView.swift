import CleanKit
import ComposableArchitecture
import DesignSystem
import SwiftUI

struct SweepResultView: View {
  let store: StoreOf<SweepFeature>
  let run: SweepFeature.Run

  var body: some View {
    ScrollView {
      VStack(spacing: Spacing.large) {
        if run.celebrates {
          BroomView(.done, size: 160)
        } else {
          BroomView(.idle, size: 120, held: true)
        }
        Text(.sweepResultTitle(cleaned: run.cleaned.count, items: itemCount(run.reports.count + run.notStarted)))
          .font(Typography.headline)
        Text(freed)
          .foregroundStyle(Palette.secondaryText)
        if let gap = gapLine {
          Text(gap).detailStyle().foregroundStyle(Palette.secondaryText)
        }
        if run.notStarted > 0 {
          Text(.sweepResultStopped(items: itemCount(run.notStarted)))
        }
        ForEach(run.failed) { report in
          NoticeRow(
            title: String(localized: .sweepResultFailed(
              folder: report.planned.item.name, size: size(report.planned.item.sizeInBytes)
            )),
            message: report.outcome.refusal?.message ?? "",
            systemImage: "exclamationmark.triangle"
          ) {
            Button(.sweepResultRetryButton) { store.send(.retryTapped(report.id)) }
          }
          .padding(Spacing.medium)
          .background(Palette.rowBackground, in: RoundedRectangle(cornerRadius: Spacing.small))
        }
        ForEach(run.undoNotes, id: \.self) { note in
          Text(note).detailStyle().foregroundStyle(Palette.destructive)
        }
        summary(.trash, String(localized: .sweepResultTrashed), "trash")
        summary(.officialCommand, String(localized: .sweepResultCommands), "terminal")
        summary(.deletePermanently, String(localized: .sweepResultDeleted), "xmark.bin")
        HStack {
          if run.trashedBytes > 0, !run.undone {
            Button(.sweepResultUndoButton) { store.send(.undoTapped) }
          }
          if run.trashedBytes > 0 { Button(.sweepResultOpenTrashButton) { store.send(.openTrashTapped) } }
          Button(.sweepResultDoneButton) { store.send(.doneTapped) }
            .primaryButton()
        }
      }
      .frame(maxWidth: 520)
      .padding(Spacing.xLarge)
      .frame(maxWidth: .infinity)
    }
    .defaultScrollAnchor(.center, for: .alignment)
  }

  private var freed: String {
    let now = String(localized: .sweepResultFreed(size: size(run.freedBytes)))
    guard run.trashedBytes > 0 else { return now }
    return String(localized: .sweepResultFreedAndTrash(freed: now, size: size(run.trashedBytes)))
  }

  /// Only when the free space did not rise as much as the cleanup freed.
  private var gapLine: String? {
    switch run.spaceGap {
    case .none:
      nil
    case let .snapshots(count, oldest):
      String(localized: .sweepResultGapSnapshots(
        count: count, since: oldest.formatted(date: .abbreviated, time: .omitted)))
    case .mayTakeAWhile:
      String(localized: .sweepResultGapWait)
    }
  }

  @ViewBuilder
  private func summary(_ method: CleanMethod, _ text: String, _ systemImage: String) -> some View {
    let reports = run.cleaned.filter { $0.planned.method == method }
    if !reports.isEmpty {
      HStack {
        Label(.sweepResultSummaryLine(items: itemCount(reports.count), action: text), systemImage: systemImage)
        Spacer()
        SizeText(reports.reduce(0) { $0 + $1.outcome.freedBytes + $1.outcome.trashedBytes })
      }
    }
  }
}
