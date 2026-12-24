import AppFeature
import SwiftUI

/// Starts the app, or only the nightly cleanup when the launch agent asks.
@main
enum Launcher {
  static func main() {
    guard CommandLine.arguments.contains(NightlyCleanup.argument) else {
      VassouraApp.main()
      return
    }
    Task.detached {
      await NightlyCleanup.run()
      exit(0)
    }
    dispatchMain()
  }
}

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
