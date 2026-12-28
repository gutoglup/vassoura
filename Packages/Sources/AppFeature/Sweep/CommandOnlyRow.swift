import ComposableArchitecture
import DesignSystem
import SwiftUI

/// A folder the app won't touch: no checkbox, only the command to copy.
struct CommandOnlyRow: View {
  let store: StoreOf<SweepFeature>
  let item: SweepFeature.Item

  var body: some View {
    HStack(spacing: Spacing.medium) {
      RowLabel(item.name, help: item.url.path(percentEncoded: false)) {
        Text(item.verdict.explanation)
          .detailStyle()
          .fixedSize(horizontal: false, vertical: true)
        if let command = item.commandToCopy {
          Text(command)
            .font(Typography.rowDetail.monospaced())
            .textSelection(.enabled)
        }
      }
      Spacer(minLength: Spacing.large)
      StatusColumn(.review)
      Group {
        if let command = item.commandToCopy {
          Button(.sweepRowCommandCopyButton) { store.send(.copyCommandTapped(command)) }
        }
      }
      .frame(width: 170)
      SizeText(item.sizeInBytes, isColumn: true)
    }
    .padding(.vertical, Spacing.xSmall)
    .padding(.leading, Spacing.large)
  }
}
