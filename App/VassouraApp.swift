import AppFeature
import SwiftUI

/// Closing the window leaves the app in the menu bar.
final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    false
  }
}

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

    Window("Weekly Report", id: WeeklyReportRootView.windowID) {
      WeeklyReportRootView(mainWindowID: "main")
    }

    Window("Disks", id: DisksRootView.windowID) {
      DisksRootView()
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
