import CleanKit
import ComposableArchitecture
import DesignSystem
import SwiftUI

/// One suggestion: checkbox, why it is here, status, method and size.
struct SweepRow: View {
  let store: StoreOf<SweepFeature>
  let item: SweepFeature.Item

  var body: some View {
    let app = store.blocked[item.path]
    let method = store.state.method(of: item)
    HStack(spacing: Spacing.medium) {
      Toggle(
        item.name,
        isOn: Binding(get: { store.state.isSelected(item) }, set: { store.send(.itemToggled(item.path, $0)) })
      )
      .toggleStyle(.checkbox)
      .labelsHidden()
      .disabled(app != nil)
      RowLabel(item.name, help: item.url.path(percentEncoded: false)) {
        Group {
          if let app {
            Label(CleanRefusal.appRunning(app).message, systemImage: "pause.circle")
          } else {
            Text(explanation(method))
          }
        }
        .detailStyle()
        .fixedSize(horizontal: false, vertical: true)
        if app == nil, let command = item.commandToCopy {
          HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Text(.sweepRowCommandAlternative(command: command))
              .detailStyle()
              .textSelection(.enabled)
            Button(.sweepRowCommandCopyButton) { store.send(.copyCommandTapped(command)) }
              .buttonStyle(.link)
              .font(Typography.rowDetail)
          }
        }
        if method == .deletePermanently {
          Label(.sweepReviewDeleteDetail, systemImage: "exclamationmark.triangle")
            .font(Typography.rowDetail)
            .foregroundStyle(Palette.destructive)
        }
      }
      Spacer(minLength: Spacing.large)
      StatusColumn(item.verdict.status == .canSweep ? .canSweep : .review)
      Group {
        if app != nil {
          Button(.sweepResultRetryButton) { store.send(.retryBlockedTapped(item.path)) }
        } else {
          Picker(
            .sweepRowMethodLabel(name: item.name),
            selection: Binding(get: { method }, set: { store.send(.methodChosen(item.path, $0)) })
          ) {
            ForEach(item.methods, id: \.self) { Text($0.title).tag($0) }
          }
          .labelsHidden()
        }
      }
      .frame(width: 170)
      SizeText(item.sizeInBytes, isColumn: true)
    }
    .padding(.vertical, Spacing.xSmall)
    .padding(.leading, Spacing.large)
    .contextMenu {
      Button(.sweepRowKeepMenu) { store.send(.keepTapped(item.path)) }
    }
  }

  private func explanation(_ method: CleanMethod) -> String {
    if let lastActive = item.project?.lastActive ?? item.buildProject?.lastActive {
      return String(localized: .sweepRowProjectQuiet(date: lastActive.formatted(RelativeDate.style)))
    }
    guard method == .officialCommand, let command = item.command else { return item.verdict.explanation }
    return String(localized: .sweepRowCommandRuns(detail: item.verdict.explanation, command: command.line))
  }
}
