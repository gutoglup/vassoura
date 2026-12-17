import Darwin
import Foundation

enum EntryKind: Sendable {
  case file
  case directory
  case symlink
  case other
}

/// One directory entry as returned by `getattrlistbulk`.
struct RawEntry: Sendable {
  var name: String
  var kind: EntryKind
  var device: UInt32
  var fileID: UInt64
  var linkCount: UInt32
  var allocatedBytes: Int64
  var modified: Date
  var accessed: Date
  var mayShareBlocks: Bool
  var isPurgeable: Bool
}

/// Reads whole directories with `getattrlistbulk`: one syscall returns many
/// entries with all the attributes the scanner needs, so no per-file `stat`.
///
/// Uses a 32 KB buffer, which is what Apple recommends for this call.
enum DirectoryReader {
  private static let bufferSize = 32 * 1024
  private static let extFlagsMayShareBlocks: UInt64 = 0x1 // EF_MAY_SHARE_BLOCKS
  private static let extFlagsPurgeable: UInt64 = 0x8 // EF_IS_PURGEABLE

  /// Returns the entries of `path`, or the `errno` if the folder cannot be opened or read.
  static func read(_ path: String) -> Result<[RawEntry], ReadFailure> {
    let descriptor = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard descriptor >= 0 else { return .failure(ReadFailure(code: errno)) }
    defer { close(descriptor) }

    var request = attrlist()
    request.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
    request.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
      | attrgroup_t(ATTR_CMN_NAME | ATTR_CMN_DEVID | ATTR_CMN_OBJTYPE)
      | attrgroup_t(ATTR_CMN_MODTIME | ATTR_CMN_ACCTIME | ATTR_CMN_FILEID)
    request.fileattr = attrgroup_t(ATTR_FILE_LINKCOUNT | ATTR_FILE_ALLOCSIZE)
    request.forkattr = attrgroup_t(ATTR_CMNEXT_EXT_FLAGS)
    let options = UInt64(FSOPT_PACK_INVAL_ATTRS | FSOPT_ATTR_CMN_EXTENDED | FSOPT_NOFOLLOW)

    var entries: [RawEntry] = []
    let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 8)
    defer { buffer.deallocate() }

    while true {
      let count = getattrlistbulk(descriptor, &request, buffer, bufferSize, options)
      if count < 0 { return .failure(ReadFailure(code: errno)) }
      if count == 0 { break }
      var cursor = buffer
      for _ in 0..<Int(count) {
        let length = Int(cursor.loadUnaligned(as: UInt32.self))
        if let entry = parse(cursor, length: length) { entries.append(entry) }
        cursor += length
      }
    }
    return .success(entries)
  }

  struct ReadFailure: Error, Sendable {
    let code: Int32
  }

  // Layout (all fields 4-byte aligned, `PACK_INVAL_ATTRS` keeps it fixed):
  // length, returned attrs (5 × u32), name ref, devid, objtype, modtime,
  // acctime, fileid, then file attrs (linkcount, allocsize), then ext flags.
  private static func parse(_ start: UnsafeRawPointer, length: Int) -> RawEntry? {
    var offset = MemoryLayout<UInt32>.size // length
    offset += MemoryLayout<attribute_set_t>.size

    let nameRefOffset = offset
    let nameDelta = Int(start.loadUnaligned(fromByteOffset: offset, as: Int32.self))
    offset += MemoryLayout<attrreference_t>.size
    let device = start.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
    offset += 4
    let objectType = start.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
    offset += 4
    let modified = timespec(at: start, offset: &offset)
    let accessed = timespec(at: start, offset: &offset)
    let fileID = start.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
    offset += 8
    let linkCount = start.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
    offset += 4
    let allocated = start.loadUnaligned(fromByteOffset: offset, as: Int64.self)
    offset += 8
    let extFlags = start.loadUnaligned(fromByteOffset: offset, as: UInt64.self)

    let namePointer = (start + nameRefOffset + nameDelta).assumingMemoryBound(to: CChar.self)
    let name = String(cString: namePointer)
    guard name != ".", name != ".." else { return nil }

    let kind: EntryKind
    switch objectType {
    case UInt32(VREG.rawValue): kind = .file
    case UInt32(VDIR.rawValue): kind = .directory
    case UInt32(VLNK.rawValue): kind = .symlink
    default: kind = .other
    }

    return RawEntry(
      name: name,
      kind: kind,
      device: device,
      fileID: fileID,
      linkCount: linkCount,
      allocatedBytes: allocated,
      modified: modified,
      accessed: accessed,
      mayShareBlocks: extFlags & extFlagsMayShareBlocks != 0,
      isPurgeable: extFlags & extFlagsPurgeable != 0
    )
  }

  private static func timespec(at start: UnsafeRawPointer, offset: inout Int) -> Date {
    let seconds = start.loadUnaligned(fromByteOffset: offset, as: Int.self)
    let nanos = start.loadUnaligned(fromByteOffset: offset + 8, as: Int.self)
    offset += 16
    return Date(timeIntervalSince1970: TimeInterval(seconds) + TimeInterval(nanos) / 1e9)
  }
}
