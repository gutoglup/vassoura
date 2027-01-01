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
        try WidgetSummaryClient.liveValue.write(WidgetSummary(freeBytes: free, sweepableBytes: nil, scanDate: nil))
      }
    } catch {
      ModuleLog.app.failure("The scheduled cleanup failed", error)
    }
  }
}
