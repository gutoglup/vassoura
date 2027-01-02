import Foundation

/// Where the Trash of a disk is. The startup disk keeps it in the home folder.
/// Any other disk keeps one per user in `.Trashes` at its root, so it is read
/// only when the disk's mount point is known.
public enum TrashFolder {
  public static func url(on volume: VolumeSpace, home: URL, user: uid_t) -> URL? {
    if volume.isStartupDisk {
      return home.appending(path: ".Trash", directoryHint: .isDirectory)
    }
    guard let mountPoint = volume.mountPoint else { return nil }
    return mountPoint
      .appending(path: ".Trashes", directoryHint: .isDirectory)
      .appending(path: String(user), directoryHint: .isDirectory)
  }
}
