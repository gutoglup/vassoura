import Darwin

/// Adds up what removing a set of names gives back. A file with several names
/// (hard links) counts once, and only when every one of them is in the set:
/// a name left elsewhere keeps its bytes on the disk.
struct FreedBytes {
  private struct File: Hashable {
    let device: dev_t
    let fileID: ino_t
  }

  private(set) var total: Int64 = 0
  /// Names not seen yet, of the files that have more than one.
  private var namesLeft: [File: Int] = [:]

  /// `info` is the `lstat` of one name of a regular file, each name once.
  mutating func add(_ info: stat, bytes: Int64) {
    guard info.st_nlink > 1 else {
      total += bytes
      return
    }
    let file = File(device: info.st_dev, fileID: info.st_ino)
    let left = namesLeft[file, default: Int(info.st_nlink)] - 1
    namesLeft[file] = left
    if left == 0 { total += bytes }
  }
}
