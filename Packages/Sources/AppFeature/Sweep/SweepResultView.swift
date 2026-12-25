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
        Text("\(run.cleaned.count) of \(itemCount(run.reports.count + run.notStarted)) cleaned")
          .font(Typography.headline)
        Text(freed)
          .foregroundStyle(Palette.secondaryText)
        if run.notStarted > 0 {
          Text("Stopped. \(itemCount(run.notStarted)) left untouched.")
        }
        ForEach(run.failed) { report in
          NoticeRow(
            title: String(localized: """
              \(report.planned.item.name) wasn't cleaned, \(size(report.planned.item.sizeInBytes))
              """),
            message: report.outcome.refusal?.message ?? "",
            systemImage: "exclamationmark.triangle"
          ) {
            Button("Try Again") { store.send(.retryTapped(report.id)) }
          }
          .padding(Spacing.medium)
          .background(Palette.rowBackground, in: RoundedRectangle(cornerRadius: Spacing.small))
        }
        summary(.trash, String(localized: "moved to the Trash"), "trash")
        summary(.officialCommand, String(localized: "cleaned by official commands"), "terminal")
        summary(.deletePermanently, String(localized: "deleted permanently"), "xmark.bin")
        HStack {
          if run.trashedBytes > 0 { Button("Open Trash") { store.send(.openTrashTapped) } }
          Button("Done") { store.send(.doneTapped) }
            .buttonStyle(.borderedProminent)
        }
      }
      .frame(maxWidth: 520)
      .padding(Spacing.xLarge)
      .frame(maxWidth: .infinity)
    }
    .defaultScrollAnchor(.center, for: .alignment)
  }

  private var freed: String {
    let now = String(localized: "\(size(run.freedBytes)) freed.")
    guard run.trashedBytes > 0 else { return now }
    return String(localized: "\(now) Emptying the Trash frees another \(size(run.trashedBytes)).")
  }

  @ViewBuilder
  private func summary(_ method: CleanMethod, _ text: String, _ systemImage: String) -> some View {
    let reports = run.cleaned.filter { $0.planned.method == method }
    if !reports.isEmpty {
      HStack {
        Label("\(itemCount(reports.count)) \(text)", systemImage: systemImage)
        Spacer()
        SizeText(reports.reduce(0) { $0 + $1.outcome.freedBytes + $1.outcome.trashedBytes })
      }
    }
  }
}
