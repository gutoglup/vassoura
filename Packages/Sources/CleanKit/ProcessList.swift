import Darwin

/// The processes running on this Mac, asked to the system with `sysctl`, which
/// also works inside the App Sandbox.
package struct ProcessList: Sendable {
  package struct Entry: Equatable, Sendable {
    package var userID: uid_t
    /// The executable's name, cut by the system at 16 characters.
    package var name: String
    /// Arguments joined by spaces. `nil` when the system does not tell, as for
    /// another person's process.
    package var command: String?
  }

  /// Every process but this one. `nil` when they can't be listed.
  package var entries: @Sendable () -> [Entry]?
  var userID: uid_t = getuid()

  /// The processes as they are now, listed once, to ask about many folders.
  /// Never for the check made right before removing something.
  package func snapshot() -> Self {
    let taken = entries()
    return Self(entries: { taken }, userID: userID)
  }

  /// Whether a process matches the pattern, by name or command line, as
  /// `pgrep -f` does. Any doubt counts as running.
  package func isRunning(_ pattern: String) -> Bool {
    guard let entries = entries() else { return true }
    let isFound = entries.contains { entry in
      [entry.name, entry.command].compactMap { $0 }
        .contains { $0.range(of: pattern, options: .regularExpression) != nil }
    }
    if isFound { return true }
    // If none of the person's command lines can be read, they are being
    // withheld, and "not found" would mean nothing.
    let own = entries.filter { $0.userID == userID }
    return !own.isEmpty && own.allSatisfy { $0.command == nil }
  }
}

extension ProcessList {
  package static let live = Self(entries: { systemEntries() })

  private static func systemEntries() -> [Entry]? {
    var query = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
    var size = 0
    guard sysctl(&query, u_int(query.count), nil, &size, nil, 0) == 0 else { return nil }
    // Room for processes that start between the two calls.
    var list = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 64)
    size = list.count * MemoryLayout<kinfo_proc>.stride
    guard sysctl(&query, u_int(query.count), &list, &size, nil, 0) == 0, size > 0 else { return nil }
    let ownID = getpid()
    return list.prefix(size / MemoryLayout<kinfo_proc>.stride)
      .filter { $0.kp_proc.p_pid != ownID }
      .map { process in
        var comm = process.kp_proc.p_comm
        // Lossy on purpose: a name that is not UTF-8 must still be matched.
        // swiftlint:disable:next optional_data_string_conversion
        let name = withUnsafeBytes(of: &comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return Entry(
          userID: process.kp_eproc.e_ucred.cr_uid, name: name, command: command(of: process.kp_proc.p_pid)
        )
      }
  }

  private static func command(of processID: pid_t) -> String? {
    var query = [CTL_KERN, KERN_PROCARGS2, processID]
    var size = 0
    guard sysctl(&query, u_int(query.count), nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctl(&query, u_int(query.count), &buffer, &size, nil, 0) == 0 else { return nil }
    return command(from: buffer.prefix(size))
  }

  /// The buffer holds the argument count, the executable path, padding, the
  /// arguments and then the environment, which must not be matched.
  static func command(from buffer: some Collection<UInt8>) -> String? {
    let countSize = MemoryLayout<Int32>.size
    guard buffer.count > countSize else { return nil }
    let count = buffer.prefix(countSize).reversed().reduce(0) { $0 << 8 | Int($1) }
    let afterPath = buffer.dropFirst(countSize).drop { $0 != 0 }.drop { $0 == 0 }
    let arguments = afterPath.split(separator: 0, maxSplits: max(count, 0), omittingEmptySubsequences: false)
      .prefix(max(count, 0))
    guard !arguments.isEmpty else { return nil }
    // swiftlint:disable:next optional_data_string_conversion
    return arguments.map { String(decoding: $0, as: UTF8.self) }.joined(separator: " ")
  }
}
