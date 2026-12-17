import AppKit
import Dependencies
import DependenciesMacros
import Foundation

/// Checks Full Disk Access and opens the matching pane in System Settings.
@DependencyClient
public struct DiskAccessClient: Sendable {
  public var status: @Sendable () async -> DiskAccessStatus = { .unknown }
  public var openSettings: @Sendable () async -> Void
}

extension DiskAccessClient {
  /// Privacy & Security → Full Disk Access.
  public static let settingsURL = URL(string: settingsAddress)! // swiftlint:disable:this force_unwrapping

  private static let settingsAddress =
    "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
}

extension DiskAccessClient: DependencyKey {
  public static let liveValue = Self(
    status: { DiskAccessProbe.live().check() },
    openSettings: {
      await MainActor.run {
        _ = NSWorkspace.shared.open(DiskAccessClient.settingsURL)
      }
    }
  )

  public static let previewValue = Self(
    status: { .granted },
    openSettings: {}
  )

  public static let testValue = Self()
}

extension DependencyValues {
  public var diskAccess: DiskAccessClient {
    get { self[DiskAccessClient.self] }
    set { self[DiskAccessClient.self] = newValue }
  }
}
