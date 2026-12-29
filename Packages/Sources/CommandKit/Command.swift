import CleanKit
import Dependencies
import Foundation
import LogKit
import RulesKit

/// The `vassoura` command. Input and output are passed in, so it can be tested.
public struct Command: Sendable {
  public static let usage = """
    usage:
      vassoura scan <folder> [--json]
      vassoura explain <folder> [--json]
      vassoura clean <folder>... [--official] [--dry-run]
      vassoura mcp [--root <folder>]

    scan and explain only read. clean shows what it would remove and asks you to
    type "yes" in a terminal; folders go to the Trash. --official runs the owning
    tool's cleanup command instead, where Vassoura knows one. mcp serves read-only
    tools over standard input and output, for folders inside --root (your home
    folder by default).
    """

  var write: @Sendable (String) -> Void
  var readLine: @Sendable () -> String?
  /// Whether a person is at a terminal to answer.
  var isInteractive: Bool

  public init(
    write: @escaping @Sendable (String) -> Void,
    readLine: @escaping @Sendable () -> String?,
    isInteractive: Bool
  ) {
    self.write = write
    self.readLine = readLine
    self.isInteractive = isInteractive
  }

  /// Returns the exit status.
  public func run(_ arguments: [String]) async -> Int32 {
    var rest = Array(arguments.dropFirst())
    switch arguments.first {
    case "scan", "explain":
      let json = Self.take("--json", from: &rest)
      guard rest.count == 1, let folder = Self.folder(rest[0]) else { return fail(rest.first) }
      return arguments.first == "scan" ? await scan(folder, json: json) : await explain(folder, json: json)
    case "clean":
      let official = Self.take("--official", from: &rest)
      let dryRun = Self.take("--dry-run", from: &rest)
      let folders = rest.compactMap(Self.folder)
      guard !rest.isEmpty, folders.count == rest.count else { return fail(rest.first { Self.folder($0) == nil }) }
      return await clean(folders, official: official, dryRun: dryRun)
    case "mcp":
      return await serve(rest)
    default:
      write(Self.usage)
      return arguments.first == "help" || arguments.first == "--help" ? 0 : 64
    }
  }

  private static func take(_ flag: String, from arguments: inout [String]) -> Bool {
    guard let index = arguments.firstIndex(of: flag) else { return false }
    arguments.remove(at: index)
    return true
  }

  private func serve(_ arguments: [String]) async -> Int32 {
    var root = FileManager.default.homeDirectoryForCurrentUser
    if arguments.count == 2, arguments[0] == "--root", let folder = Self.folder(arguments[1]) {
      root = folder
    } else if !arguments.isEmpty {
      return fail(nil)
    }
    let server = MCPServer(root: root)
    while let line = readLine() {
      if let reply = await server.reply(to: line) { write(reply) }
    }
    return 0
  }

  /// An existing folder, with links resolved. `nil` for anything else, options included.
  static func folder(_ path: String) -> URL? {
    guard !path.hasPrefix("-") else { return nil }
    let url = URL(filePath: (path as NSString).expandingTildeInPath).standardizedFileURL
    var isDirectory: ObjCBool = false
    let exists = FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory)
    return exists && isDirectory.boolValue ? url : nil
  }

  private func fail(_ argument: String?) -> Int32 {
    if let argument { write("Not a folder or a known option: \(argument)") }
    write(Self.usage)
    return 64
  }

  private func scan(_ folder: URL, json: Bool) async -> Int32 {
    do {
      let report = try await Inspector.report(folder, limit: 20)
      if json {
        write(Self.json(report))
        return 0
      }
      write("\(report.root): \(Self.size(report.totalBytes))")
      if report.unreadableFolders > 0 {
        write("\(report.unreadableFolders) folders couldn't be read, so sizes are incomplete.")
      }
      write("\nRecognized by a rule:")
      for item in report.recognized { write(Self.line(item)) }
      write("\nLargest inside:")
      for item in report.largest { write(Self.line(item)) }
      return 0
    } catch {
      ModuleLog.command.failure("The scan failed", error)
      write("The folder couldn't be scanned.")
      return 1
    }
  }

  private func explain(_ folder: URL, json: Bool) async -> Int32 {
    let report = await Inspector.explain(folder)
    if json {
      write(Self.json(report))
      return 0
    }
    write(Self.line(report))
    write(report.explanation)
    if let command = report.command { write("Official cleanup: \(command)") }
    if let app = report.blockedBy { write("\(app) is open. Quit it before cleaning.") }
    return 0
  }

  /// The official command to run, or none for the Trash. A missing command is
  /// said out loud, and a folder only it can clean is left alone.
  private func choose(official: Bool, _ verdict: FolderVerdict) -> (OfficialCommand?, isLeftAlone: Bool) {
    @Dependency(\.cleaner) var cleaner
    guard official, let command = OfficialCommand.forRule(verdict.ruleID) else { return (nil, false) }
    guard !cleaner.canRun(command) else { return (command, false) }
    write("    The \(command.name) command wasn't found.")
    if verdict.isUserData { write("    Only that command can clean it: it will not be removed.") }
    return (nil, verdict.isUserData)
  }

  private func clean(_ folders: [URL], official: Bool, dryRun: Bool) async -> Int32 {
    @Dependency(\.rules) var rules
    @Dependency(\.cleaner) var cleaner

    var items: [CleanItem] = []
    for folder in folders {
      let verdict = rules.verdict(folder)
      var bytes: Int64?
      do {
        bytes = try await Inspector.scan(folder).totalBytes
      } catch {
        ModuleLog.command.failure("The size of an item couldn't be read", error)
      }
      write(Self.line(FolderReport(folder, bytes: bytes, verdict: verdict)))
      write("    \(verdict.explanation)")
      if verdict.status == .protected {
        write("    Protected: it will not be removed.")
        continue
      }
      let (command, isLeftAlone) = choose(official: official, verdict)
      if isLeftAlone { continue }
      write(command.map { "    Will run: \($0.line)" } ?? "    Will be moved to the Trash.")
      items.append(
        CleanItem(folder: folder, method: command == nil ? .trash : .officialCommand, offeredAs: verdict.status)
      )
    }

    if dryRun || items.isEmpty {
      write("Nothing was removed.")
      return 0
    }
    guard isInteractive else {
      write("Nothing was removed: cleaning needs a person at a terminal to confirm.")
      return 1
    }
    write("Type yes to continue:")
    guard readLine() == "yes" else {
      write("Nothing was removed.")
      return 1
    }

    var status: Int32 = 0
    for await outcome in cleaner.clean(items) {
      let path = outcome.item.folder.path(percentEncoded: false)
      if let refusal = outcome.refusal {
        write("\(path): \(refusal.message)")
        status = 1
      } else if outcome.item.method == .trash {
        write("\(path): \(Self.size(outcome.trashedBytes)) moved to the Trash.")
      } else {
        write("\(path): \(Self.size(outcome.freedBytes)) freed.")
      }
    }
    return status
  }

  static func size(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file))
  }

  private static func line(_ item: FolderReport) -> String {
    let status = item.status == "can_sweep" ? "can sweep" : item.status
    let owner = item.owner.map { " (\($0))" } ?? ""
    let bytes = item.bytes.map { "\(size($0))  " } ?? ""
    return "\(bytes)[\(status)] \(item.path)\(owner)"
  }

  static func json(_ value: some Encodable) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return (try? encoder.encode(value)).flatMap { String(bytes: $0, encoding: .utf8) } ?? "{}"
  }
}
