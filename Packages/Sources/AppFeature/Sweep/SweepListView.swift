import ComposableArchitecture
import DesignSystem
import SwiftUI

struct SweepListView: View {
  let store: StoreOf<SweepFeature>

  var body: some View {
    let selected = store.selected
    VStack(spacing: 0) {
      Heading(
        String(localized: "Selected: \(itemCount(selected.count)) · \(size(selected.total))"),
        subtitle: String(localized: "Safe items start selected. Anything marked Review waits for you.")
      )
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(Spacing.large)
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
              Text("Only their own command cleans these")
              Text("Run it in Terminal. Vassoura can't, and the Trash would take your data with it.")
                .detailStyle()
            }
          }
        }
      }
      BottomBar {
        Text(
          store.isSearching
            ? "Still looking at your projects…" : "Nothing is removed until you confirm the review."
        )
        .detailStyle()
        Spacer()
        Button("Simulate") { store.send(.simulateTapped) }
        Button("Review \(itemCount(selected.count))…") { store.send(.reviewTapped) }
          .buttonStyle(.borderedProminent)
      }
      .disabled(selected.isEmpty)
    }
  }
}
