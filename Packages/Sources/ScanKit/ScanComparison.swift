/// A folder whose size differs between two scans.
public struct FolderChange: Equatable, Identifiable, Sendable {
  /// Folder names from the scan root.
  public let path: [String]
  public let bytesBefore: Int64
  public let bytesAfter: Int64

  public init(path: [String], bytesBefore: Int64, bytesAfter: Int64) {
    self.path = path
    self.bytesBefore = bytesBefore
    self.bytesAfter = bytesAfter
  }

  public var id: [String] { path }
  public var delta: Int64 { bytesAfter - bytesBefore }
}

/// What grew and what shrank between two scans of the same folder.
public struct ScanComparison: Equatable, Sendable {
  /// Smaller changes are not listed.
  public static let minimumChange: Int64 = 100_000_000

  /// Largest change first.
  public let grew: [FolderChange]
  public let shrank: [FolderChange]

  public var grownBytes: Int64 { grew.reduce(0) { $0 + $1.delta } }
  public var shrunkBytes: Int64 { shrank.reduce(0) { $0 + $1.delta } }

  public init(grew: [FolderChange], shrank: [FolderChange]) {
    self.grew = grew
    self.shrank = shrank
  }

  /// Names the folder responsible for a change, not every folder above it.
  ///
  /// A folder for which `isUnit` is true is listed as a whole. Any other is
  /// opened while the folders inside explain at least half of its change.
  /// Keys are paths from the scan root, joined by "/". A folder missing from
  /// a scan was too small to be kept, so it counts as empty.
  public static func between(
    _ before: [String: Int64], _ after: [String: Int64], isUnit: ([String]) -> Bool
  ) -> Self {
    var children: [[String]: [[String]]] = [:]
    for key in Set(before.keys).union(after.keys) {
      let path = key.split(separator: "/").map(String.init)
      guard !path.isEmpty else { continue }
      children[Array(path.dropLast()), default: []].append(path)
    }

    func change(_ path: [String]) -> FolderChange {
      let key = path.joined(separator: "/")
      return FolderChange(path: path, bytesBefore: before[key] ?? 0, bytesAfter: after[key] ?? 0)
    }

    var found: [FolderChange] = []
    var pending = children[[]] ?? []
    while let path = pending.popLast() {
      let folder = change(path)
      let inside = (children[path] ?? []).map(change).filter { abs($0.delta) >= minimumChange }
      let explained = inside.reduce(0) { $0 + abs($1.delta) }
      if !isUnit(path), !inside.isEmpty, explained >= abs(folder.delta) / 2 {
        pending += inside.map(\.path)
      } else if abs(folder.delta) >= minimumChange {
        found.append(folder)
      }
    }

    let sorted = found.sorted { (abs($1.delta), $0.path.joined()) < (abs($0.delta), $1.path.joined()) }
    return Self(grew: sorted.filter { $0.delta > 0 }, shrank: sorted.filter { $0.delta < 0 })
  }
}
