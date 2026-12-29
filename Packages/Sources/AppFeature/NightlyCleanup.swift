import AutomationKit
import Foundation
import LogKit

/// What the app does when the launch agent starts it, without any window.
public enum NightlyCleanup {
  public static let argument = "--nightly-cleanup"

  /// Runs if a cleanup is due. What was cleaned is written to the history.
  public static func run() async {
    do {
      _ = try await NightlyRun.live().run()
    } catch {
      ModuleLog.app.failure("The scheduled cleanup failed", error)
    }
  }
}
