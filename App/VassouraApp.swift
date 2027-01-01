import AppFeature
import SwiftUI

/// Closing the window leaves the app in the menu bar.
final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    false
  }

  #if DIRECT
  @MainActor
  func applicationDidFinishLaunching(_ notification: Notification) {
    DirectUpdates.launch()
  }
  #endif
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
    Window("app.window.main.title", id: "main") {
      RootView()
    }
    .windowToolbarStyle(.unified)
    .commands {
      AppCommands()
      #if DIRECT
      DirectUpdateCommands()
      #endif
    }

    Window("app.window.sentLog.title", id: SentLogRootView.windowID) {
      SentLogRootView()
    }

    Window("app.window.runner.title", id: RunnerRootView.windowID) {
      RunnerRootView()
    }

    Window("app.window.weeklyReport.title", id: WeeklyReportRootView.windowID) {
      WeeklyReportRootView(mainWindowID: "main")
    }

    Window("app.window.disks.title", id: DisksRootView.windowID) {
      DisksRootView()
    }

    Settings {
      #if DIRECT
      SettingsRootView(
        extraTab: SettingsExtraTab(UpdateText.settingsTitle, systemImage: "arrow.triangle.2.circlepath") {
          DirectUpdateSettingsView()
        }
      )
      #else
      SettingsRootView()
      #endif
    }

    MenuBarExtra {
      MenuBarRootView(mainWindowID: "main")
    } label: {
      MenuBarLabel(mainWindowID: "main")
    }
    .menuBarExtraStyle(.window)
  }
}
