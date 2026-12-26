import ComposableArchitecture
import DesignSystem
import SwiftUI

/// The last look before anything is removed. Permanent deletions come first,
/// and then Return cancels.
struct SweepReviewSheet: View {
  let store: StoreOf<SweepFeature>

  var body: some View {
    let items = store.review ?? []
    let permanent = items.using(.deletePermanently)
    VStack(alignment: .leading, spacing: Spacing.large) {
      Heading(
        String(localized: "Clean \(itemCount(items.count))?"),
        subtitle: String(localized: "\(size(items.total)) in total. Check the list before you go on.")
      )
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.large) {
          MethodList(
            title: String(localized: """
              Deleted permanently
              """), note: String(localized: """
              Skips the Trash. This can't be undone.
              """),
            systemImage: "exclamationmark.triangle", method: .deletePermanently, items: permanent
          )
          MethodList(
            title: String(localized: "Goes to the Trash"),
            note: String(localized: "You can put these back. The space is freed when you empty the Trash."),
            systemImage: "trash", method: .trash, items: items.using(.trash)
          )
          MethodList(
            title: String(localized: "Official commands to run"),
            note: String(localized: "They don't use the Trash, and may free less than the folder's size."),
            systemImage: "terminal", method: .officialCommand, items: items.using(.officialCommand)
          )
        }
      }
      .frame(maxHeight: 320)
      HStack {
        if !permanent.isEmpty {
          Text("Return cancels.")
            .detailStyle()
        }
        Spacer()
        if permanent.isEmpty {
          Button("Cancel") { store.send(.reviewCancelled) }
            .keyboardShortcut(.cancelAction)
          Button("Clean \(itemCount(items.count))") { store.send(.confirmTapped) }
            .keyboardShortcut(.defaultAction)
            .primaryButton()
        } else {
          Button("Cancel") { store.send(.reviewCancelled) }
            .keyboardShortcut(.defaultAction)
          Button(role: .destructive) {
            store.send(.confirmTapped)
          } label: {
            Text("Clean and Delete Permanently").foregroundStyle(Palette.destructive)
          }
        }
      }
    }
    .padding(Spacing.xLarge)
    .frame(width: 520)
    .onExitCommand { store.send(.reviewCancelled) }
  }
}
