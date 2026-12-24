import AppFeature
import SwiftUI

/// Closing the window leaves the app in the menu bar.
final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    false
  }
}

@main
struct VassouraApp: App {
  @NSApplicationDelegateAdaptor private var delegate: AppDelegate

  var body: some Scene {
    Window("Vassoura", id: "main") {
      RootView()
    }
    .windowToolbarStyle(.unified)

    Window("What Was Sent", id: SentLogRootView.windowID) {
      SentLogRootView()
    }

    Window("GitHub Actions Runner", id: RunnerRootView.windowID) {
      RunnerRootView()
    }

    Settings {
      SettingsRootView()
    }

    MenuBarExtra {
      MenuBarRootView(mainWindowID: "main")
    } label: {
      MenuBarLabel(mainWindowID: "main")
    }
    .menuBarExtraStyle(.window)
  }
}
