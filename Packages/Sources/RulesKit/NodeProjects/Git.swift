import Foundation

/// Read-only questions to git about a repository that may not be trusted.
///
/// A repository's own configuration can name programs for git to run, so
/// those settings are switched off, and nothing is ever written or fetched.
struct Git: Sendable {
  struct Failure: Error {}

  let executable: URL
  var timeout: TimeInterval = 30

  /// The installed git, or `nil`. `/usr/bin/git` is avoided on purpose: without
  /// the developer tools it opens an install dialog.
  static func installed() -> Self? {
    var candidates: [String] = []
    if let developer = try? run(URL(filePath: "/usr/bin/xcode-select"), ["-p"], timeout: 10) {
      candidates.append(developer.trimmingCharacters(in: .whitespacesAndNewlines) + "/usr/bin/git")
    }
    candidates += ["/opt/homebrew/bin/git", "/usr/local/bin/git"]
    let path = candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    return path.map { Self(executable: URL(filePath: $0)) }
  }

  func output(_ arguments: [String], in folder: URL, overrides: [String] = []) throws -> String {
    let settings = [
      "core.fsmonitor=false", "core.hooksPath=/dev/null", "core.untrackedCache=false", "protocol.allow=never",
    ] + overrides
    return try Self.run(
      executable,
      ["-C", folder.path(percentEncoded: false)] + settings.flatMap { ["-c", $0] } + arguments,
      timeout: timeout
    )
  }

  /// Settings that switch off the content filters the repository itself defines.
  /// Filters from the person's own configuration (such as Git LFS) stay.
  func filterOverrides(in folder: URL) throws -> [String] {
    // Exit status 1 means no filter at all.
    let listed = (try? output(
      ["config", "--show-scope", "--name-only", "--get-regexp", #"^filter\..*\.(clean|smudge|process)$"#],
      in: folder
    )) ?? ""
    return listed.split(separator: "\n").flatMap { line -> [String] in
      let fields = line.split(separator: "\t", maxSplits: 1).map(String.init)
      guard fields.count == 2, fields[0] == "local" || fields[0] == "worktree" else { return [] }
      let key = fields[1]
      let filter = key[..<(key.lastIndex(of: ".") ?? key.endIndex)]
      return ["\(key)=", "\(filter).required=false"]
    }
  }

  /// Where git looks for the person's configuration. git stops if it finds it
  /// and may not read it, so without access the sandbox's own home is used.
  private static var configurationHome: URL {
    let real = HomeFolder.real
    return FileManager.default.isReadableFile(atPath: real.path(percentEncoded: false))
      ? real : FileManager.default.homeDirectoryForCurrentUser
  }

  private static func run(_ executable: URL, _ arguments: [String], timeout: TimeInterval) throws -> String {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    // A clean environment: no inherited GIT_DIR or similar.
    process.environment = [
      "HOME": Self.configurationHome.path(percentEncoded: false),
      "PATH": "/usr/bin:/bin",
      "GIT_OPTIONAL_LOCKS": "0",
      "GIT_NO_LAZY_FETCH": "1",
      "GIT_TERMINAL_PROMPT": "0",
    ]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice
    try process.run()
    let watchdog = DispatchWorkItem { process.terminate() }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)
    // Read before waiting, so a long answer can't fill the pipe and stall.
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    watchdog.cancel()
    guard process.terminationReason == .exit, process.terminationStatus == 0 else { throw Failure() }
    return String(bytes: data, encoding: .utf8) ?? ""
  }
}
