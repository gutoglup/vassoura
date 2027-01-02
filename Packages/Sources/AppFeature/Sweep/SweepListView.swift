import ComposableArchitecture
import DesignSystem
import SwiftUI

struct SweepListView: View {
  let store: StoreOf<SweepFeature>
  @Environment(\.openSettings) private var openSettings

  var body: some View {
    let selected = store.selected
    VStack(spacing: 0) {
      Heading(
        String(localized: .sweepListSelected(items: itemCount(selected.count), size: size(selected.total))),
        subtitle: String(localized: .sweepListSafeSelected)
      )
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(Spacing.large)
      if let kept = store.justKept {
        HStack {
          Text(.sweepKeepNotice)
          Spacer()
          Button(.sweepKeepUndoButton) { store.send(.undoKeepTapped) }
        }
        .padding(.horizontal, Spacing.large)
        .padding(.bottom, Spacing.small)
      }
      Divider()
      List {
        ForEach(store.groups) { group in
          Section {
            ForEach(group.items) { item in
              SweepRow(store: store, item: item)
            }
          } header: {
            SweepGroupHeader(store: store, group: group)
          }
        }
        if !store.commandOnly.isEmpty {
          Section {
            ForEach(store.commandOnly) { item in
              CommandOnlyRow(store: store, item: item)
            }
          } header: {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
              Text(.sweepListCommandOnlyTitle)
              Text(.sweepListCommandOnlyDetail)
                .detailStyle()
            }
          }
        }
      }
      if store.keptCount > 0 {
        // At the end of the list: a quiet line that opens the kept folders in Settings.
        HStack {
          Text(.sweepKeptSummary(count: store.keptCount))
          Spacer()
          // The list of kept folders is in Settings, under General.
          Button(.sweepKeptShowButton) { openSettings() }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, Spacing.large)
        .padding(.vertical, Spacing.small)
      }
      BottomBar {
        Text(.sweepListConfirmNotice)
          .detailStyle()
        Spacer()
        Button(.sweepListSimulateButton) { store.send(.simulateTapped) }
        Button(.sweepSimulationReviewButton(items: itemCount(selected.count))) { store.send(.reviewTapped) }
          .primaryButton()
      }
      .disabled(selected.isEmpty)
    }
  }
}
