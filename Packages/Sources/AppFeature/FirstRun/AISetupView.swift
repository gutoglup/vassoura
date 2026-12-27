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
        Text("You can change this later in Settings, AI.")
          .detailStyle()
        Spacer()
        if store.settings.provider == .off {
          Button("Skip for Now", action: close)
            .keyboardShortcut(.cancelAction)
        } else {
          Button("Done", action: close)
            .primaryButton()
        }
      }
      .padding(Spacing.large)
    }
    // Fits inside the smallest window.
    .frame(width: 640, height: 460)
  }
}
