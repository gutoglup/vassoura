import Dependencies
import DependenciesMacros
import Foundation

/// Facts about the volume a folder lives on.
@DependencyClient
public struct VolumeClient: Sendable {
  /// Space that can still be used, including what macOS can purge.
  public var freeBytes: @Sendable (_ folder: URL) -> Int64? = { _ in nil }
}

extension VolumeClient: DependencyKey {
  public static let liveValue = Self(
    freeBytes: { folder in
      try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        .volumeAvailableCapacityForImportantUsage
    }
  )
  public static let previewValue = liveValue
  public static let testValue = Self()
}

extension DependencyValues {
  public var volume: VolumeClient {
    get { self[VolumeClient.self] }
    set { self[VolumeClient.self] = newValue }
  }
}
