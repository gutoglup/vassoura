import Foundation
import LogKit

/// Where the Trash put an item, and which item it is. Written when it is
/// moved, so the way back does not depend on the name alone.
public struct TrashedItem: Codable, Equatable, Sendable {
  /// The place the Trash gave it, as the system reported it.
  public var trashPath: String
  public var device: UInt64
  public var fileID: UInt64

  public init(trashPath: String, device: UInt64, fileID: UInt64) {
    self.trashPath = trashPath
    self.device = device
    self.fileID = fileID
  }
}

/// Why an item can't be put back. Each one is said to the person.
public enum PutBackRefusal: Error, Equatable, Sendable {
  /// Old history line, or an item that was not moved to the Trash by the app.
  case notRecorded
  case trashEmptied
  /// The item in the Trash is not the one that was moved there.
  case changedInTrash
  case placeTaken
  case parentMissing
  /// The original place is reached through a link.
  case throughLink
  case failed(String)
}

/// Puts an item back where it was. It checks everything again right before
/// moving, and never overwrites.
struct PutBack: Sendable {
  var move: @Sendable (URL, URL) throws -> Void = { try FileManager.default.moveItem(at: $0, to: $1) }
  /// Folders above this one are checked for links, down to (not including) it.
  /// Home by default: links above home are system ones (`/var`, `/tmp`) and
  /// would refuse everything.
  var boundary: String = NSHomeDirectory()

  func perform(_ record: CleanRecord) -> Result<Void, PutBackRefusal> {
    let outcome = check(record).flatMap { trash in
      do {
        try move(URL(fileURLWithPath: trash.trashPath), URL(fileURLWithPath: record.path))
        return .success(())
      } catch {
        ModuleLog.cleanup.failure("An item couldn't be put back", error)
        return .failure(PutBackRefusal.failed(error.localizedDescription))
      }
    }
    return outcome
  }

  /// Every condition that must hold right before the move.
  private func check(_ record: CleanRecord) -> Result<TrashedItem, PutBackRefusal> {
    guard let trashed = record.trashed else { return .failure(.notRecorded) }
    guard let inTrash = FileIdentity(path: trashed.trashPath) else { return .failure(.trashEmptied) }
    guard inTrash.device == trashed.device, inTrash.fileID == trashed.fileID else {
      return .failure(.changedInTrash)
    }
    let parent = URL(fileURLWithPath: record.path).deletingLastPathComponent()
      .path(percentEncoded: false).withoutTrailingSlash
    guard let folder = FileIdentity(path: parent) else { return .failure(.parentMissing) }
    guard !folder.isLink, folder.device == inTrash.device else { return .failure(.throughLink) }
    guard folder.isDirectory else { return .failure(.parentMissing) }
    guard !hasLinkAbove(record.path) else { return .failure(.throughLink) }
    guard FileIdentity(path: record.path) == nil else { return .failure(.placeTaken) }
    return .success(trashed)
  }
}

extension PutBack {
  /// Whether any folder between the item and `boundary` is a link. Outside
  /// `boundary` (another volume, for example) the walk goes up to the mount
  /// point of the item's volume, so a link there is seen too.
  func hasLinkAbove(_ path: String) -> Bool {
    let base = boundary.withoutTrailingSlash
    let underBoundary = path.hasPrefix(base + "/")
    var current = Self.parent(of: path)
    while current != "/", !underBoundary || current.hasPrefix(base + "/") {
      guard let folder = FileIdentity(path: current) else { return false }
      if folder.isLink { return true }
      let above = Self.parent(of: current)
      if !underBoundary, FileIdentity(path: above)?.device != folder.device { return false }
      current = above
    }
    return false
  }

  static func parent(of path: String) -> String {
    URL(fileURLWithPath: path).deletingLastPathComponent().path(percentEncoded: false).withoutTrailingSlash
  }
}

/// What `lstat` tells about a path, without following a link.
struct FileIdentity: Equatable {
  let device: UInt64
  let fileID: UInt64
  let isDirectory: Bool
  let isLink: Bool

  init?(path: String) {
    var info = stat()
    guard lstat(path, &info) == 0 else { return nil }
    let type = info.st_mode & S_IFMT
    device = UInt64(truncatingIfNeeded: info.st_dev)
    fileID = UInt64(truncatingIfNeeded: info.st_ino)
    isDirectory = type == S_IFDIR
    isLink = type == S_IFLNK
  }
}
