import Foundation

/// The folders the person chose to keep: never suggested, never cleaned. One
/// JSON file, readable only by the person, shared by the app, the scheduled
/// cleanup and the command line. It never leaves the Mac.
public struct KeptFolders: Sendable {
  let file: URL

  public static var defaultFile: URL {
    URL.applicationSupportDirectory.appending(path: "Vassoura/kept-folders.json")
  }

  public init(file: URL) {
    self.file = file
  }

  /// The kept folders as they were stored. A missing file is an empty list;
  /// a file that exists but can't be read or decoded throws, so the caller
  /// never treats an unreadable list as an empty one.
  public func load() throws -> [URL] {
    let path = file.path(percentEncoded: false)
    guard FileManager.default.fileExists(atPath: path) else { return [] }
    let paths = try JSONDecoder().decode([String].self, from: Data(contentsOf: file))
    return paths.map { URL(filePath: $0) }
  }

  /// Keeps the folder, by its real path. Keeping it twice changes nothing.
  public func keep(_ folder: URL) throws {
    var paths = try load().map { $0.path(percentEncoded: false) }
    let path = Self.resolved(folder).path(percentEncoded: false)
    guard !paths.contains(path) else { return }
    paths.append(path)
    try write(paths)
  }

  /// Stops keeping the folder. Folders no longer listed are left alone.
  public func stopKeeping(_ folder: URL) throws {
    let key = Self.key(folder)
    let paths = try load().filter { Self.key($0) != key }.map { $0.path(percentEncoded: false) }
    try write(paths)
  }

  private func write(_ paths: [String]) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    let data = try JSONEncoder().encode(paths)
    try data.write(to: file, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
  }

  /// Components of the real path, in lower case: a link, a "..", or another
  /// letter case reach the same folder, and the same key.
  static func key(_ folder: URL) -> [String] {
    resolved(folder).pathComponents.map { $0.lowercased() }
  }

  static func resolved(_ folder: URL) -> URL {
    folder.standardizedFileURL.resolvingSymlinksInPath()
  }

  /// Whether the folder is a kept one, inside one, or contains one.
  public static func overlaps(_ folder: URL, _ kept: [URL]) -> URL? {
    let path = key(folder)
    return kept.first { other in
      let otherKey = key(other)
      return otherKey.starts(with: path) || path.starts(with: otherKey)
    }
  }
}
