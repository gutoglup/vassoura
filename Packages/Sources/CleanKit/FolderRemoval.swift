import Foundation

/// Deletes a folder for good, including one a tool wrote read-only. Go makes its module cache read-only, and
/// a folder without write permission can't lose its files, so the folders inside are made writable first.
/// Symbolic links are left alone: changing one would change the file it points to, outside the folder.
enum FolderRemoval {
  static func remove(_ folder: URL) throws {
    let manager = FileManager.default
    let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
    var folders = [folder]
    if let items = manager.enumerator(at: folder, includingPropertiesForKeys: keys) {
      for case let item as URL in items {
        let values = try item.resourceValues(forKeys: Set(keys))
        if values.isDirectory == true, values.isSymbolicLink != true { folders.append(item) }
      }
    }
    for item in folders {
      let path = item.path(percentEncoded: false)
      let mode = try manager.attributesOfItem(atPath: path)[.posixPermissions] as? NSNumber
      try manager.setAttributes([.posixPermissions: (mode?.intValue ?? 0o755) | 0o700], ofItemAtPath: path)
    }
    try manager.removeItem(at: folder)
  }
}
