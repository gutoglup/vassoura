import Darwin

/// What removing a file gives back on its own. On APFS a clone (`cp -c`) shares
/// its blocks with the file it copies, so its allocated size counts bytes that
/// stay on the disk while the other copy exists.
enum PrivateSize {
  /// The bytes only this file uses, or nil when the volume can't tell them
  /// (not APFS, or the file is gone).
  static func of(_ path: String) -> Int64? {
    var request = attrlist()
    request.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
    request.forkattr = attrgroup_t(ATTR_CMNEXT_PRIVATESIZE)
    // The reply is packed: a length of 4 bytes, then the size of 8 bytes, at offset 4.
    var reply = [UInt8](repeating: 0, count: 12)
    let status = getattrlist(
      path, &request, &reply, reply.count,
      UInt32(FSOPT_NOFOLLOW) | UInt32(FSOPT_ATTR_CMN_EXTENDED)
    )
    guard status == 0, reply.withUnsafeBytes({ $0.loadUnaligned(as: UInt32.self) }) == 12 else { return nil }
    return reply.withUnsafeBytes { Int64($0.loadUnaligned(fromByteOffset: 4, as: off_t.self)) }
  }

  /// What removing one name of a file frees. A file with other names keeps its
  /// bytes, so hard links count as they always did: by their allocated size.
  static func freed(by info: stat, at path: String, allocated: Int64) -> Int64 {
    guard info.st_nlink == 1, let unshared = of(path) else { return allocated }
    return min(unshared, allocated)
  }
}
