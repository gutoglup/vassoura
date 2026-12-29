import Foundation

/// The end of what a command wrote to standard error, read without ever waiting
/// for it: a process it left behind may keep the pipe open.
final class ErrorTail {
  private static let limit = 8 * 1024
  private let handle: FileHandle
  private var data = Data()
  private var isCut = false

  init(_ handle: FileHandle) {
    self.handle = handle
    let descriptor = handle.fileDescriptor
    _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
  }

  /// Takes what is there now. Call it while the command runs, or a full pipe
  /// stalls it.
  func read() {
    var buffer = [UInt8](repeating: 0, count: 4096)
    // Bounded, so that a command that never stops writing can't hold the caller.
    for _ in 0..<256 {
      let count = Darwin.read(handle.fileDescriptor, &buffer, buffer.count)
      guard count > 0 else { return }
      data.append(contentsOf: buffer[..<count])
      if data.count > Self.limit {
        data = Data(data.suffix(Self.limit))
        isCut = true
      }
    }
  }

  /// The last lines, fit to be shown and kept: no secret and no personal path.
  func lines(home: URL) -> String {
    // Line by line, so that bytes that are not UTF-8 cost only their own line its accents.
    var lines = data.split { $0 == UInt8(ascii: "\n") || $0 == UInt8(ascii: "\r") }
      .map { String(bytes: $0, encoding: .utf8) ?? String(bytes: $0, encoding: .isoLatin1) ?? "" }
    // The first line may be half of one, past recognizing what it holds.
    if isCut, !lines.isEmpty { lines.removeFirst() }
    return Self.clean(lines, home: home)
  }

  static func clean(_ lines: [String], home: URL, count: Int = 5, width: Int = 200) -> String {
    // A private key spans lines that look like nothing on their own.
    if lines.contains(where: { $0.contains("PRIVATE KEY-----") }) { return "" }
    let readable = lines.map { line in
      // Terminal colors, then any other control character.
      let plain = line.replacing(/\x1B\[[0-9;?]*[A-Za-z]/, with: "")
      return String(String.UnicodeScalarView(plain.unicodeScalars.filter { $0.properties.generalCategory != .control }))
        .trimmingCharacters(in: .whitespaces)
    }
    return readable.filter { !$0.isEmpty }.suffix(count)
      .map { String(withoutSecrets(withoutPaths($0, home: home)).prefix(width)) }
      .joined(separator: "\n")
  }

  private static func withoutSecrets(_ line: String) -> String {
    line
      // A name and password inside an address.
      .replacing(/:\/\/[^\/\s]*@/, with: "://…@")
      // The rest of the line after a name that announces a secret.
      .replacing(
        /(?i)((?:token|secret|password|passwd|api[_-]?key|authorization|_auth|credential|cookie)[\w.-]*["']?\s*[:=]).*/
      ) { "\($0.output.1) …" }
      .replacing(/(?i)\b(bearer|basic)\s+[A-Za-z0-9._~+\/=-]{8,}/) { "\($0.output.1) …" }
      // Shapes of well-known keys, and any other long run of letters and digits.
      .replacing(/\b(?:gh[pousr]_|github_pat_|npm_|sk-|xox[a-z]-|AKIA|eyJ)[A-Za-z0-9._-]{8,}/, with: "…")
      .replacing(/[A-Za-z0-9+_=-]{32,}/) { match in
        match.output.contains(where: \.isNumber) ? "…" : String(match.output)
      }
      .replacing(/[\w.+-]+@[\w-]+(?:\.[\w-]+)*\.[A-Za-z]{2,}/, with: "…")
  }

  /// The home folder becomes `~`. Other accounts, disks and temporary folders
  /// lose their names, and so does the account name wherever else it appears.
  private static func withoutPaths(_ line: String, home: URL) -> String {
    var root = home.path(percentEncoded: false)
    while root.count > 1, root.hasSuffix("/") { root.removeLast() }
    let user = home.lastPathComponent
    var line = line
    if root.count > 1 { line = line.replacingOccurrences(of: root, with: "~", options: .caseInsensitive) }
    line =
      line
      .replacing(/(?i)\/(Users|Volumes)\/[^\/'":]+/) { "/\($0.output.1)/…" }
      .replacing(/(?:\/private)?\/var\/folders\/[^\/\s'":]+\/[^\/\s'":]+/, with: "/var/folders/…")
    if user.count > 2 { line = line.replacingOccurrences(of: user, with: "…", options: .caseInsensitive) }
    return line
  }
}
