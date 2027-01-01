import Foundation
import Sparkle

/// Wraps Sparkle 2. Used only by the direct download, never by the App Store build.
@MainActor
public final class SparkleUpdater {
  private let controller: SPUStandardUpdaterController

  /// Starts Sparkle without checking yet: the first automatic check waits for the person's consent.
  public init() {
    controller = SPUStandardUpdaterController(
      startingUpdater: false,
      updaterDelegate: nil,
      userDriverDelegate: nil
    )
  }

  /// Starts the updater. Call only after the person has agreed to automatic checks.
  public func start() throws {
    try controller.updater.start()
  }

  public var canCheckForUpdates: Bool {
    controller.updater.canCheckForUpdates
  }

  /// Automatic checks are off until `start()` and the consent; Sparkle stores this choice.
  public var automaticallyChecksForUpdates: Bool {
    get { controller.updater.automaticallyChecksForUpdates }
    set { controller.updater.automaticallyChecksForUpdates = newValue }
  }

  public var lastUpdateCheckDate: Date? {
    controller.updater.lastUpdateCheckDate
  }

  /// "Check for Updates…": the person asked, so Sparkle shows its own dialog.
  public func checkForUpdates() {
    controller.checkForUpdates(nil)
  }
}
