import ComposableArchitecture
import DesignSystem
import SwiftUI

/// The free-space card on the Folders screen. It explains where the used space goes,
/// but only where the explanation is offered (the startup disk).
struct FoldersFreeSpaceCard: View {
  let folders: StoreOf<FoldersFeature>
  let value: String?

  var body: some View {
    let freeCard = SummaryCard(
      String(localized: .foldersHeaderFreeTitle), value: value,
      systemImage: "internaldrive", tint: Palette.freeSpace
    )
    if folders.isSpaceExplanationOffered {
      Button {
        folders.send(.spaceExplanationPresented(true))
      } label: {
        freeCard
      }
      .buttonStyle(.plain)
      .help(String(localized: .foldersSpaceExplainLabel))
      .popover(
        isPresented: Binding(
          get: { folders.isExplainingSpace },
          set: { folders.send(.spaceExplanationPresented($0)) }
        )
      ) {
        SpaceAccountView(reading: folders.spaceReading, account: folders.spaceAccount)
      }
    } else {
      freeCard
    }
  }
}
