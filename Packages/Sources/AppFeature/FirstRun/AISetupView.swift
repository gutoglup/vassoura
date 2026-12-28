import ComposableArchitecture
import DesignSystem
import SwiftUI

/// The AI settings, offered before the first scan. Nothing has to be chosen.
struct AISetupView: View {
  let store: StoreOf<AISettingsFeature>
  let close: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      AISettingsView(store: store)
      Divider()
      HStack {
        Text(.firstRunAiLaterDetail)
          .detailStyle()
        Spacer()
        if store.settings.provider == .off {
          Button(.firstRunAiSkipButton, action: close)
            .keyboardShortcut(.cancelAction)
        } else {
          Button(.firstRunAiDoneButton, action: close)
            .primaryButton()
        }
      }
      .padding(Spacing.large)
    }
    // Fits inside the smallest window.
    .frame(width: 640, height: 460)
  }
}
