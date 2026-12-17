import Foundation

/// Detects Full Disk Access by trying to read locations that macOS only
/// opens to apps with that permission.
///
/// macOS has no public API that answers this directly, so the probe reads
/// the first protected location that exists. `FileManager.isReadableFile`
/// is not enough: it checks POSIX permissions, not privacy (TCC) rules.
public struct DiskAccessProbe: Sendable {
  /// Locations that need Full Disk Access, most reliable first.
  public let candidates: [URL]

  public init(candidates: [URL]) {
    self.candidates = candidates
  }

  /// The probe used by the app, based on the current user's home folder.
  public static func live(
    homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
  ) -> Self {
    let library = homeDirectory.appending(path: "Library", directoryHint: .isDirectory)
    return Self(candidates: [
      library.appending(path: "Application Support/com.apple.TCC/TCC.db"),
      library.appending(path: "Safari/Bookmarks.plist"),
      library.appending(path: "Mail", directoryHint: .isDirectory),
    ])
  }

  public func check() -> DiskAccessStatus {
    let fileManager = FileManager.default
    for candidate in candidates {
      var isDirectory: ObjCBool = false
      guard fileManager.fileExists(atPath: candidate.path(percentEncoded: false), isDirectory: &isDirectory)
      else { continue }
      return canRead(candidate, isDirectory: isDirectory.boolValue) ? .granted : .limited
    }
    return .unknown
  }

  private func canRead(_ url: URL, isDirectory: Bool) -> Bool {
    if isDirectory {
      return (try? FileManager.default.contentsOfDirectory(
        at: url,
        includingPropertiesForKeys: nil
      )) != nil
    }
    guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
    try? handle.close()
    return true
  }
}
