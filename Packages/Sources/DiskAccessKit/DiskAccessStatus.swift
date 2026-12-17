/// Whether Vassoura can read the whole disk.
public enum DiskAccessStatus: Equatable, Sendable {
  /// Not checked yet, or no probe location exists on this Mac.
  case unknown
  /// Full Disk Access is granted.
  case granted
  /// Full Disk Access is missing: the app works in limited mode and reports
  /// which folders it could not read.
  case limited
}
