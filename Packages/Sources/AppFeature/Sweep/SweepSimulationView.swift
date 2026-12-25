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
            Heading(String(localized: """
              Simulation
              """), subtitle: String(localized: """
              Nothing on your Mac was changed. This is what a real cleanup would do.
              """))
            Spacer()
          }
          .padding(Spacing.large)
          .overlay(
            RoundedRectangle(cornerRadius: Spacing.medium)
              .strokeBorder(Palette.secondaryText, style: StrokeStyle(lineWidth: 1, dash: [5]))
          )
          HStack(alignment: .top) {
            StatFigure(String(localized: "Free now"), value: describe(now))
            StatFigure(String(localized: "Free right after"), value: describe(after))
            StatFigure(
              String(localized: """
                Free once the Trash is emptied
                """), value: describe(after.map { $0 + items.using(.trash).total })
            )
          }
          Divider()
          MethodList(
            title: String(localized: """
              Would delete permanently
              """), note: String(localized: """
              These couldn't be put back.
              """),
            systemImage: "exclamationmark.triangle", method: .deletePermanently,
            items: items.using(.deletePermanently)
          )
          MethodList(
            title: String(localized: "Would move to the Trash"), note: String(localized: "You could put these back."),
            systemImage: "trash", method: .trash, items: items.using(.trash)
          )
          MethodList(
            title: String(localized: "Would run official commands"),
            note: String(localized: "Without the Trash. They may free less than the folder's size."),
            systemImage: "terminal", method: .officialCommand, items: items.using(.officialCommand)
          )
        }
        .padding(Spacing.large)
      }
      BottomBar {
        Spacer()
        Button("Back to List") { store.send(.backToListTapped) }
        Button("Review \(itemCount(items.count))…") { store.send(.reviewTapped) }
          .buttonStyle(.borderedProminent)
          .disabled(items.isEmpty)
      }
    }
  }

  private func describe(_ bytes: Int64?) -> String {
    bytes.map(size) ?? String(localized: "Unknown")
  }
}
