import Foundation
import LogKit
import RulesKit

/// A large file picked by hand, as CleanKit saw it when it asked the person to
/// confirm. Files are the person's things: a scan never offers one, and only a
/// person's own choice moves one, to the Trash.
public struct FileReview: Equatable, Sendable {
  public var file: URL
  /// The folder that was scanned. It is never removed, nor anything that holds it.
  public var scanRoot: URL
  public var sizeInBytes: Int64
  /// Another name (a hard link) points at the same data, so removing this one
  /// may free less than its size.
  public var hasOtherNames: Bool
  /// What the file was. A file that changed since then is not moved.
  var snapshot = FileSnapshot()

  public init(file: URL, scanRoot: URL, sizeInBytes: Int64, hasOtherNames: Bool = false) {
    self.file = file
    self.scanRoot = scanRoot
    self.sizeInBytes = sizeInBytes
    self.hasOtherNames = hasOtherNames
  }

  public var item: CleanItem {
    CleanItem(folder: file, method: .trash, offeredAs: .review)
  }
}

/// Enough about one file to notice that it changed. Reading it does not count:
/// the access time is left out, so Quick Look does not make it look changed.
struct FileSnapshot: Equatable, Sendable {
  var device: UInt64 = 0
  var fileID: UInt64 = 0
  var size: Int64 = 0
  var allocated: Int64 = 0
  var modifiedSeconds = 0
  var modifiedNanoseconds = 0
  var linkCount: UInt64 = 0
}

/// The same as the packages `ScanKit` does not look inside.
private let filePackageExtensions: Set<String> = [
  "app", "bundle", "framework", "pkg", "xcarchive", "photoslibrary", "musiclibrary", "tvlibrary",
  "imovielibrary", "fcpbundle", "logicx", "band", "vmwarevm", "pvm", "utm",
]

extension Cleaner {
  /// Looks over a large file picked by hand. It is refused by every check a
  /// folder has, and by the ones for a file: a link, a package around it, or
  /// anything that is not a regular file.
  func reviewFile(_ file: URL, scanRoot: URL) throws(CleanRefusal) -> FileReview {
    _ = try allowedByPath(file, scanRoot: scanRoot)
    let snapshot = try inspectFile(file, scanRoot: scanRoot)
    var review = FileReview(
      file: file, scanRoot: scanRoot, sizeInBytes: snapshot.allocated, hasOtherNames: snapshot.linkCount > 1)
    review.snapshot = snapshot
    return review
  }

  /// Checks the file again, then moves it to the Trash. It never deletes.
  func trashFile(_ review: FileReview) async -> CleanOutcome {
    var outcome = CleanOutcome(item: review.item)
    do {
      try history.prepare()
    } catch {
      ModuleLog.cleanup.failure("The history can't be written, so nothing was moved", error)
      outcome.refusal = .historyUnavailable
      return outcome
    }
    do {
      try moveFile(review, &outcome)
    } catch {
      outcome.refusal = error
    }
    record(outcome)
    return outcome
  }

  private func moveFile(_ review: FileReview, _ outcome: inout CleanOutcome) throws(CleanRefusal) {
    _ = try allowedByPath(review.file, scanRoot: review.scanRoot)
    let snapshot = try inspectFile(review.file, scanRoot: review.scanRoot)
    guard snapshot == review.snapshot else { throw .changedSinceReview }
    do {
      if let inTrash = try moveToTrash(review.file) {
        outcome.trashed = TrashedItem(
          trashPath: inTrash.path(percentEncoded: false), device: snapshot.device, fileID: snapshot.fileID)
      }
    } catch {
      // It stays where it is: there is no other way to remove it.
      ModuleLog.cleanup.failure("A file couldn't be moved to the Trash", error)
      throw .failed(error.localizedDescription)
    }
    outcome.trashedBytes = snapshot.allocated
  }

  /// Only a regular file, with no package around it inside the scanned folder.
  private func inspectFile(_ file: URL, scanRoot: URL) throws(CleanRefusal) -> FileSnapshot {
    var info = stat()
    guard lstat(file.path(percentEncoded: false).withoutTrailingSlash, &info) == 0 else { throw .missing }
    switch info.st_mode & S_IFMT {
    case S_IFREG: break
    case S_IFLNK: throw .symbolicLink
    default: throw .changedSinceReview
    }
    let root = scanRoot.standardizedFileURL.pathComponents.count
    let parents = file.standardizedFileURL.pathComponents.dropFirst(root).dropLast()
    guard !parents.contains(where: { filePackageExtensions.contains(($0 as NSString).pathExtension.lowercased()) })
    else { throw .protected }
    guard let disk = device(file) else { throw .otherVolume }
    return FileSnapshot(
      device: disk, fileID: UInt64(info.st_ino), size: Int64(info.st_size),
      allocated: Int64(info.st_blocks) * 512, modifiedSeconds: Int(info.st_mtimespec.tv_sec),
      modifiedNanoseconds: Int(info.st_mtimespec.tv_nsec), linkCount: UInt64(info.st_nlink))
  }
}
