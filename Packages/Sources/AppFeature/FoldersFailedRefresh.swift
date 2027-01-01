import ComposableArchitecture
import DesignSystem
import ScanKit
import SwiftUI

/// The previous results stay on screen: this says how old they are.
struct FoldersFailedRefresh: View {
  let store: StoreOf<AppFeature>
  let scan: IndexedScan

  var body: some View {
    let when = scan.updatedAt.formatted(date: .abbreviated, time: .shortened)
    var text = AttributedString(String(localized: .foldersScanFailedTitle))
    text.inlinePresentationIntent = .stronglyEmphasized
    text += AttributedString(" " + String(localized: .foldersScanFailedDetail(date: when)))
    return HStack(spacing: Spacing.medium) {
      Image(systemName: "info.circle")
        .foregroundStyle(Palette.secondaryText)
        .accessibilityHidden(true)
      Text(text)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: Spacing.large)
      Button(.foldersScanRetryButton) { store.send(.scanButtonTapped) }
    }
    .padding(Spacing.medium)
    .background(Palette.secondaryText.opacity(0.08), in: RoundedRectangle(cornerRadius: Spacing.small))
    .padding([.horizontal, .top], Spacing.medium)
  }
}
