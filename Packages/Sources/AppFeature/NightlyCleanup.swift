import AutomationKit
import Foundation
import LogKit
import RulesKit
import ScanKit

/// What the app does when the launch agent starts it, without any window.
public enum NightlyCleanup {
  public static let argument = "--nightly-cleanup"

  /// Runs if a cleanup is due. What was cleaned is written to the history.
  public static func run() async {
    do {
      guard case .finished = try await NightlyRun.live().run() else { return }
      // What was swept is no longer measured: the widget shows free space and no date.
      if let free = VolumeClient.liveValue.freeBytes(HomeFolder.real) {
        let summary = WidgetSummary.afterCleanup(freeBytes: free, limitGB: WidgetSummaryLimit.chosen)
        try WidgetSummaryClient.liveValue.write(summary)
      }
    } catch {
      ModuleLog.app.failure("The scheduled cleanup failed", error)
    }
  }
}

/// The low space limit the person chose in the menu bar, read from the same storage.
enum WidgetSummaryLimit {
  static var chosen: Int { UserDefaults.standard.object(forKey: "lowSpaceLimitGB") as? Int ?? 20 }
}
