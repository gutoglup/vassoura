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
        Text("Choose what Vassoura may read").font(.title2.bold())
        Text("It reads these folders to measure them. Nothing is removed without your review.")
          .detailStyle()
      }
      Picker(
        "Access", selection: Binding(get: { store.mode }, set: { store.send(.modeSelected($0)) })
      ) {
        Text("Home folder").tag(FolderAccessFeature.Mode.home)
        Text("Folder by folder").tag(FolderAccessFeature.Mode.choose)
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      if store.mode == .home {
        Text("macOS also asks about Documents, Desktop and Downloads. You can say no: Vassoura never removes them.")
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
            Button("Done") { store.send(.closeTapped) }.buttonStyle(.borderedProminent)
          } else {
            Button("Not Now") { store.send(.closeTapped) }
          }
        }
      }
    }
    .padding(Spacing.xLarge)
    .frame(width: 560, height: isSheet ? 440 : nil)
    .tint(Palette.accent)
    .onAppear { store.send(.appeared) }
  }

  private func row(_ folder: AccessFolder) -> some View {
    HStack(alignment: .top) {
      Image(systemName: folder.isGranted ? "checkmark.circle.fill" : "circle")
        .accessibilityLabel(folder.isGranted ? Text("Allowed") : Text("Not allowed"))
      VStack(alignment: .leading, spacing: Spacing.xSmall) {
        Text(folder.kind.title)
        Text(folder.kind.reason).detailStyle()
        Text(verbatim: folder.shortPath)
          .detailStyle()
        if folder.isLost {
          Label("Access was lost. Allow this folder again.", systemImage: "exclamationmark.triangle.fill")
            .font(Typography.rowDetail)
            .foregroundStyle(Palette.review)
        }
      }
      Spacer()
      if folder.isGranted {
        Button("Remove Access") { store.send(.revokeTapped(folder.kind)) }
      } else if folder.isPresent {
        Button("Allow…") { store.send(.allowTapped(folder.kind)) }
      } else {
        Text("Not on this Mac").detailStyle()
      }
    }
  }
}
