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

/// The two free space figures of a volume, and its size.
///
/// Finder and the header show `importantFreeBytes`, which counts the space
/// macOS can purge as free. `plainFreeBytes` leaves it out. Their difference is
/// the purgeable space. Only APFS reports the first figure: elsewhere it is 0.
public struct VolumeSpace: Equatable, Sendable {
  public var totalBytes: Int64
  public var importantFreeBytes: Int64
  public var plainFreeBytes: Int64
  /// True for the startup disk: the Time Machine snapshots are read from it only.
  public var isStartupDisk: Bool
  /// Where the disk is mounted, such as `/Volumes/Backup`. `nil` when unknown.
  public var mountPoint: URL?

  public init(
    totalBytes: Int64, importantFreeBytes: Int64, plainFreeBytes: Int64, isStartupDisk: Bool,
    mountPoint: URL? = nil
  ) {
    self.totalBytes = totalBytes
    self.importantFreeBytes = importantFreeBytes
    self.plainFreeBytes = plainFreeBytes
    self.isStartupDisk = isStartupDisk
    self.mountPoint = mountPoint
  }

  /// The used space as the disk counts it: total minus plain free space, so
  /// purgeable space is in it. Never negative.
  public var usedBytes: Int64 { max(0, totalBytes - plainFreeBytes) }
}

/// Facts about the volume a folder lives on.
@DependencyClient
public struct VolumeClient: Sendable {
  /// Space that can still be used, including what macOS can purge.
  public var freeBytes: @Sendable (_ folder: URL) -> Int64? = { _ in nil }
  public var space: @Sendable (_ folder: URL) -> VolumeSpace? = { _ in nil }
  public var volumes: @Sendable () -> [Volume] = { [] }
}

extension VolumeClient: DependencyKey {
  public static let liveValue = Self(
    freeBytes: { folder in
      try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        .volumeAvailableCapacityForImportantUsage
    },
    space: { folder in
      let keys: Set<URLResourceKey> = [
        .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
        .volumeAvailableCapacityForImportantUsageKey, .volumeUUIDStringKey, .volumeURLKey,
      ]
      guard let values = try? folder.resourceValues(forKeys: keys),
        let total = values.volumeTotalCapacity,
        let plain = values.volumeAvailableCapacity
      else { return nil }
      // The home folder is on the startup disk. Its volume is the one whose
      // Trash and snapshots are read.
      let home = FileManager.default.homeDirectoryForCurrentUser
      let homeVolume = try? home.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
      return VolumeSpace(
        totalBytes: Int64(total),
        importantFreeBytes: Int64(values.volumeAvailableCapacityForImportantUsage ?? 0),
        plainFreeBytes: Int64(plain),
        isStartupDisk: homeVolume != nil && values.volumeUUIDString == homeVolume,
        mountPoint: values.volume
      )
    },
    volumes: { Volume.connected() }
  )
  public static let previewValue = liveValue
  public static let testValue = Self(
    freeBytes: { _ in nil }, space: { _ in nil }, volumes: { [] })
}

extension DependencyValues {
  public var volume: VolumeClient {
    get { self[VolumeClient.self] }
    set { self[VolumeClient.self] = newValue }
  }
}
