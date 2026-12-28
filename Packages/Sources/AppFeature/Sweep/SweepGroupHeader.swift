import ComposableArchitecture
import DesignSystem
import SwiftUI

/// A group's tri-state checkbox, how much of it is selected and its total.
struct SweepGroupHeader: View {
  let store: StoreOf<SweepFeature>
  let group: SweepFeature.Group

  var body: some View {
    let available = group.items.filter { store.blocked[$0.path] == nil }
    let count = group.items.filter(store.state.isSelected).count
    HStack(spacing: Spacing.small) {
      // Shows the mixed state when only some are selected.
      Toggle(
        sources: available.map { item in
          Binding(get: { store.state.isSelected(item) }, set: { store.send(.groupToggled(group.id, $0)) })
        },
        isOn: \.self
      ) {
        Text(.sweepGroupSelectAllToggle(group: group.title))
      }
      .toggleStyle(.checkbox)
      .labelsHidden()
      .disabled(available.isEmpty)
      Text(group.title)
        .font(Typography.rowTitle)
        .foregroundStyle(Palette.primaryText)
      Text(.sweepGroupSelection(size: group.subtitle, selected: count, total: group.items.count))
        .detailStyle()
      Spacer()
      SizeText(group.sizeInBytes)
        .foregroundStyle(Palette.primaryText)
    }
  }
}
