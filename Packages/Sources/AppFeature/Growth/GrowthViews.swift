import DesignSystem
import SwiftUI

/// What grew since about a week ago, one folder per row. A row opens the folder in the tree.
struct GrowthListView: View {
  let growth: ScanGrowth
  let size: (Int64) -> String
  let select: (FoldersFeature.Path) -> Void
  let done: () -> Void

  var body: some View {
    NavigationStack {
      List(growth.grew) { change in
        Button {
          select(change.path)
        } label: {
          HStack {
            Text(change.path.joined(separator: " / "))
              .lineLimit(2)
            Spacer()
            Text(String(localized: .foldersGrowthValue(size: size(change.delta))))
              .monospacedDigit()
              .foregroundStyle(.secondary)
          }
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(.foldersGrowthRowHint))
      }
      .navigationTitle(Text(.foldersGrowthListTitle))
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(.foldersGrowthListDone, action: done)
        }
      }
    }
    .frame(minWidth: 420, minHeight: 320)
  }
}
