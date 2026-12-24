import AppFeature
import SwiftUI

@main
struct VassouraApp: App {
  var body: some Scene {
    Window("Vassoura", id: "main") {
      RootView()
    }
    .windowToolbarStyle(.unified)

    Window("What Was Sent", id: SentLogRootView.windowID) {
      SentLogRootView()
    }

    Settings {
      SettingsRootView()
    }
  }
}
