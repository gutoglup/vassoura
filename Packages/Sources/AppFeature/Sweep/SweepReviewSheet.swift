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
        String(localized: .sweepReviewTitle(items: itemCount(items.count))),
        subtitle: String(localized: .sweepReviewSubtitle(size: size(items.total)))
      )
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.large) {
          MethodList(
            title: String(localized: .sweepReviewDeleteTitle), note: String(localized: .sweepReviewDeleteDetail),
            systemImage: "exclamationmark.triangle", method: .deletePermanently, items: permanent
          )
          MethodList(
            title: String(localized: .sweepReviewTrashTitle),
            note: String(localized: .sweepReviewTrashDetail),
            systemImage: "trash", method: .trash, items: items.using(.trash)
          )
          MethodList(
            title: String(localized: .sweepReviewCommandsTitle),
            note: String(localized: .sweepReviewCommandsDetail),
            systemImage: "terminal", method: .officialCommand, items: items.using(.officialCommand)
          )
        }
      }
      .frame(maxHeight: 320)
      HStack {
        if !permanent.isEmpty {
          Text(.sweepReviewReturnCancels)
            .detailStyle()
        }
        Spacer()
        if permanent.isEmpty {
          Button(.sweepReviewCancelButton) { store.send(.reviewCancelled) }
            .keyboardShortcut(.cancelAction)
          Button(.sweepReviewConfirmButton(items: itemCount(items.count))) { store.send(.confirmTapped) }
            .keyboardShortcut(.defaultAction)
            .primaryButton()
        } else {
          Button(.sweepReviewCancelButton) { store.send(.reviewCancelled) }
            .keyboardShortcut(.defaultAction)
          Button(role: .destructive) {
            store.send(.confirmTapped)
          } label: {
            Text(.sweepReviewConfirmPermanentlyButton).foregroundStyle(Palette.destructive)
          }
        }
      }
    }
    .padding(Spacing.xLarge)
    .frame(width: 520)
    .onExitCommand { store.send(.reviewCancelled) }
  }
}
