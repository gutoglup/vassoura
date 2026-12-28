import ComposableArchitecture
import DesignSystem
import SwiftUI

struct SweepSimulationView: View {
  let store: StoreOf<SweepFeature>

  var body: some View {
    let items = store.selected
    let now = store.freeBytes
    let after = now.map { $0 + items.using(.officialCommand).total + items.using(.deletePermanently).total }
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
          HStack(spacing: Spacing.medium) {
            Image(systemName: "eye").font(.title2)
            Heading(String(localized: .sweepSimulationTitle), subtitle: String(localized: .sweepSimulationDetail))
            Spacer()
          }
          .padding(Spacing.large)
          .overlay(
            RoundedRectangle(cornerRadius: Spacing.medium)
              .strokeBorder(Palette.secondaryText, style: StrokeStyle(lineWidth: 1, dash: [5]))
          )
          HStack(alignment: .top) {
            StatFigure(String(localized: .sweepSimulationFreeNow), value: describe(now))
            StatFigure(String(localized: .sweepSimulationFreeAfter), value: describe(after))
            StatFigure(
              String(localized: .sweepSimulationFreeAfterEmptying),
              value: describe(after.map { $0 + items.using(.trash).total })
            )
          }
          Divider()
          MethodList(
            title: String(localized: .sweepSimulationDeleteTitle),
            note: String(localized: .sweepSimulationDeleteDetail),
            systemImage: "exclamationmark.triangle", method: .deletePermanently,
            items: items.using(.deletePermanently)
          )
          MethodList(
            title: String(localized: .sweepSimulationTrashTitle), note: String(localized: .sweepSimulationTrashDetail),
            systemImage: "trash", method: .trash, items: items.using(.trash)
          )
          MethodList(
            title: String(localized: .sweepSimulationCommandsTitle),
            note: String(localized: .sweepSimulationCommandsDetail),
            systemImage: "terminal", method: .officialCommand, items: items.using(.officialCommand)
          )
        }
        .padding(Spacing.large)
      }
      BottomBar {
        Spacer()
        Button(.sweepSimulationBackButton) { store.send(.backToListTapped) }
        Button(.sweepSimulationReviewButton(items: itemCount(items.count))) { store.send(.reviewTapped) }
          .primaryButton()
          .disabled(items.isEmpty)
      }
    }
  }

  private func describe(_ bytes: Int64?) -> String {
    bytes.map(size) ?? String(localized: .sweepSimulationFreeUnknown)
  }
}
