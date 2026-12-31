import Foundation

/// When the app may check for a new version. Pure logic, so it is tested without Sparkle.
///
/// Nothing is contacted before the person agrees, and a check or an install never runs
/// while a cleanup or the scheduled cleanup is running.
public struct UpdatePolicy: Equatable, Sendable {
  /// The person said yes to automatic checks in the consent prompt.
  public var automaticChecksAgreed: Bool
  /// The person has chosen "Check for updates automatically" in Settings.
  public var automaticChecksEnabled: Bool
  /// A cleanup or the scheduled cleanup is running now.
  public var cleanupRunning: Bool

  public init(automaticChecksAgreed: Bool, automaticChecksEnabled: Bool, cleanupRunning: Bool) {
    self.automaticChecksAgreed = automaticChecksAgreed
    self.automaticChecksEnabled = automaticChecksEnabled
    self.cleanupRunning = cleanupRunning
  }

  /// A check the person started with "Check for Updates…" is always allowed, except during a cleanup.
  public func mayCheckByHand() -> Bool {
    !cleanupRunning
  }

  /// An automatic check needs the consent first, the setting on, and no cleanup running.
  public func mayCheckAutomatically() -> Bool {
    automaticChecksAgreed && automaticChecksEnabled && !cleanupRunning
  }

  /// The app may quit to install an update only when no cleanup is running.
  public func mayQuitToInstall() -> Bool {
    !cleanupRunning
  }
}
