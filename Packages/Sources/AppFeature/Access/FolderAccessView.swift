import ComposableArchitecture
import DesignSystem
import FolderAccessKit
import SwiftUI

struct FolderAccessView: View {
  let store: StoreOf<FolderAccessFeature>
  /// A sheet at first launch can be closed; in Settings there is nothing to close.
  var isSheet = true

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.large) {
      VStack(alignment: .leading, spacing: Spacing.xSmall) {
        Text(.accessFoldersTitle).font(.title2.bold())
        Text(.accessFoldersDetail)
          .detailStyle()
      }
      Picker(
        .accessFoldersSectionTitle, selection: Binding(get: { store.mode }, set: { store.send(.modeSelected($0)) })
      ) {
        Text(.accessFoldersModeHome).tag(FolderAccessFeature.Mode.home)
        Text(.accessFoldersModeEach).tag(FolderAccessFeature.Mode.choose)
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      if store.mode == .home {
        Text(.accessFoldersOtherPromptsDetail)
          .detailStyle()
      }
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.large) {
          ForEach(store.shown) { row($0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      if let problem = store.problem {
        Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Palette.review)
      }
      if isSheet {
        HStack {
          Spacer()
          if store.hasAccess {
            Button(.accessFoldersDoneButton) { store.send(.closeTapped) }.primaryButton()
          } else {
            Button(.accessFoldersLaterButton) { store.send(.closeTapped) }
          }
        }
      }
    }
    .padding(Spacing.xLarge)
    .frame(width: 560, height: isSheet ? 440 : nil)
    .onAppear { store.send(.appeared) }
  }

  private func row(_ folder: AccessFolder) -> some View {
    HStack(alignment: .top) {
      Image(systemName: folder.isGranted ? "checkmark.circle.fill" : "circle")
        .accessibilityLabel(folder.isGranted ? Text(.accessFolderStatusAllowed) : Text(.accessFolderStatusNotAllowed))
      VStack(alignment: .leading, spacing: Spacing.xSmall) {
        Text(folder.kind.title)
        Text(folder.kind.reason).detailStyle()
        Text(verbatim: folder.shortPath)
          .detailStyle()
        if folder.isLost {
          Label(.accessFolderStatusLost, systemImage: "exclamationmark.triangle.fill")
            .font(Typography.rowDetail)
            .foregroundStyle(Palette.review)
        }
      }
      Spacer()
      if folder.isGranted {
        Button(.accessFolderRemoveButton) { store.send(.revokeTapped(folder.kind)) }
      } else if folder.isPresent {
        Button(.accessFolderAllowButton) { store.send(.allowTapped(folder.kind)) }
      } else {
        Text(.accessFolderStatusMissing).detailStyle()
      }
    }
  }
}
