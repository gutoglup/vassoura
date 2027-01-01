import ComposableArchitecture
import DesignSystem
import SwiftUI

/// The card counting the files the scan could not read on the Folders screen.
/// In limited mode it leads to the access guide.
struct FoldersUnreadCard: View {
  let store: StoreOf<AppFeature>
  let count: Int

  var body: some View {
    if store.isLimitedMode {
      Button {
        store.send(.accessGuideTapped)
      } label: {
        SummaryCard(
          String(localized: .foldersSkippedTitle), value: count.formatted(),
          systemImage: "lock.shield", tint: Palette.review
        )
      }
      .buttonStyle(.plain)
      .help(.foldersSkippedNeedsAccess)
    } else {
      SummaryCard(
        String(localized: .foldersSkippedNotReadable), value: count.formatted(),
        systemImage: "eye.slash", tint: Palette.review
      )
    }
  }
}
