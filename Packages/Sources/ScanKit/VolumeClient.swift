import Dependencies
import DependenciesMacros
import Foundation

/// A disk connected besides the startup one.
public struct Volume: Equatable, Identifiable, Sendable {
  public var url: URL
  public var name: String
  public var totalBytes: Int64
  public var freeBytes: Int64

  public var id: URL { url }

  public init(url: URL, name: String, totalBytes: Int64, freeBytes: Int64) {
    self.url = url
    self.name = name
    self.totalBytes = totalBytes
    self.freeBytes = freeBytes
  }

  /// The startup disk is in the main window, and network shares are left out:
  /// reading one through can take hours.
  static func isListed(path: String, isLocal: Bool, isBrowsable: Bool) -> Bool {
    path != "/" && isLocal && isBrowsable
  }

  static func connected() -> [Volume] {
    let keys: Set<URLResourceKey> = [
      .volumeNameKey, .volumeIsLocalKey, .volumeIsBrowsableKey, .volumeTotalCapacityKey,
      .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
    ]
    let mounted = FileManager.default.mountedVolumeURLs(
      includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]
    ) ?? []
    return mounted.compactMap { url in
      guard let values = try? url.resourceValues(forKeys: keys),
        isListed(
          path: url.path(percentEncoded: false),
          isLocal: values.volumeIsLocal ?? false, isBrowsable: values.volumeIsBrowsable ?? false
        )
      else { return nil }
      // The "important usage" figure is zero on disks that aren't APFS.
      let important = values.volumeAvailableCapacityForImportantUsage ?? 0
      return Volume(
        url: url, name: values.volumeName ?? url.lastPathComponent,
        totalBytes: Int64(values.volumeTotalCapacity ?? 0),
        freeBytes: important > 0 ? important : Int64(values.volumeAvailableCapacity ?? 0)
      )
    }
    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
}

/// Facts about the volume a folder lives on.
@DependencyClient
public struct VolumeClient: Sendable {
  /// Space that can still be used, including what macOS can purge.
  public var freeBytes: @Sendable (_ folder: URL) -> Int64? = { _ in nil }
  public var volumes: @Sendable () -> [Volume] = { [] }
}

extension VolumeClient: DependencyKey {
  public static let liveValue = Self(
    freeBytes: { folder in
      try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        .volumeAvailableCapacityForImportantUsage
    },
    volumes: { Volume.connected() }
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
