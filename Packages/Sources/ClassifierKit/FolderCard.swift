import Foundation

/// All a provider ever learns about a folder: metadata, never file contents.
///
/// It is `Encodable` so that what is sent can be shown word for word.
public struct FolderCard: Encodable, Equatable, Sendable {
  /// Upper bound of each list of names.
  public static let listLimit = 10

  /// With the home folder written as `~`, so the account name stays here.
  public let path: String
  /// Names only, largest first.
  public let largestSubfolders: [String]
  public let commonExtensions: [String]
  public let fileCount: Int
  public let sizeInBytes: Int64
  public let lastModified: Date?
  public let lastAccessed: Date?

  public init(
    folder: URL, home: URL, largestSubfolders: [String] = [], commonExtensions: [String] = [],
    fileCount: Int, sizeInBytes: Int64, lastModified: Date? = nil, lastAccessed: Date? = nil
  ) {
    path = Self.path(of: folder, home: home)
    self.largestSubfolders = largestSubfolders.prefix(Self.listLimit).map { URL(filePath: $0).lastPathComponent }
    self.commonExtensions = Array(commonExtensions.prefix(Self.listLimit))
    self.fileCount = fileCount
    self.sizeInBytes = sizeInBytes
    self.lastModified = lastModified
    self.lastAccessed = lastAccessed
  }

  private static func path(of folder: URL, home: URL) -> String {
    let names = folder.standardizedFileURL.pathComponents
    let homeNames = home.standardizedFileURL.pathComponents
    // The default file system ignores case, and so must the redaction.
    let isInHome =
      names.count >= homeNames.count
      && zip(names, homeNames).allSatisfy { $0.caseInsensitiveCompare($1) == .orderedSame }
    guard isInHome else { return folder.standardizedFileURL.path(percentEncoded: false) }
    return (["~"] + names.dropFirst(homeNames.count)).joined(separator: "/")
  }
}
