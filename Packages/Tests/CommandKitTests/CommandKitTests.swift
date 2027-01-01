import CleanKit
@testable import CommandKit
import Dependencies
import Foundation
import RulesKit
import ScanKit
import Testing

/// The cleaner is a fake: these tests see what it is asked, and nothing is removed.
struct CommandKitTests {
  private let asked = LockIsolated<[CleanItem]>([])
  private let output = LockIsolated<[String]>([])

  private func inSampleFolder(isInstalled: Bool = true, _ body: (URL) async throws -> Void) async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "vassoura-cli-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    for name in ["cache", "secret", "other"] {
      let folder = root.appending(path: name)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try Data(count: 10_000).write(to: folder.appending(path: "file"))
    }
    var rules = RulesClient()
    rules.verdict = { url in
      switch url.lastPathComponent {
      case "cache":
        FolderVerdict(status: .canSweep, explanation: "A cache.", ruleID: "npm.cache")
      case "secret":
        FolderVerdict(status: .protected, explanation: "Yours.", ruleID: "user.documents")
      default:
        .unrecognized
      }
    }
    try await withDependencies { [asked] in
      $0.scanClient = .liveValue
      $0.rules = rules
      $0.cleaner.appCheck = { { _ in nil } }
      $0.cleaner.canRun = { _ in isInstalled }
      $0.cleaner.clean = { items in
        asked.withValue { $0 += items }
        return AsyncStream { $0.finish() }
      }
    } operation: {
      try await body(root)
    }
  }

  private func command(answer: String? = nil, isInteractive: Bool = true) -> Command {
    Command(
      write: { [output] line in output.withValue { $0.append(line) } },
      readLine: { answer },
      isInteractive: isInteractive
    )
  }

  private func path(_ root: URL, _ name: String) -> String {
    root.appending(path: name).path(percentEncoded: false)
  }

  @Test func reportsWhatTheRulesKnowAndLeavesProtectedFoldersOut() async throws {
    try await inSampleFolder { root in
      let report = try await Inspector.report(root, limit: 20)
      #expect(report.recognized.map { URL(filePath: $0.path).lastPathComponent } == ["cache"])
      #expect(report.largest.count == 3)
      #expect(asked.value.isEmpty)
    }
  }

  /// A folder the person keeps is not in the report, neither as recognized nor among the largest.
  @Test func leavesKeptFoldersOutOfTheReport() async throws {
    try await inSampleFolder { root in
      try await withDependencies {
        $0.keptFolders.load = { [root.appending(path: "cache", directoryHint: .isDirectory)] }
      } operation: {
        let report = try await Inspector.report(root, limit: 20)
        #expect(report.recognized.isEmpty)
        #expect(report.largest.map { URL(filePath: $0.path).lastPathComponent }.sorted() == ["other", "secret"])
      }
    }
  }

  @Test(arguments: [nil, "", "y", "no", "YES"])
  func neverDeletesWithoutTheWordYes(answer: String?) async throws {
    try await inSampleFolder { root in
      _ = await command(answer: answer).run(["clean", path(root, "cache")])
      #expect(asked.value.isEmpty)
    }
  }

  @Test func neverDeletesWithoutAPersonAtATerminalOrOnADryRun() async throws {
    try await inSampleFolder { root in
      let piped = await command(answer: "yes", isInteractive: false).run(["clean", path(root, "cache")])
      _ = await command(answer: "yes").run(["clean", path(root, "cache"), "--dry-run"])
      #expect(piped == 1)
      #expect(asked.value.isEmpty)
    }
  }

  @Test func cleansOnlyWhatWasNamedToTheTrashAndNeverAProtectedFolder() async throws {
    try await inSampleFolder { root in
      _ = await command(answer: "yes").run(["clean", path(root, "cache"), path(root, "secret")])
      #expect(asked.value.map(\.folder.lastPathComponent) == ["cache"])
      #expect(asked.value.map(\.method) == [.trash])
    }
  }

  @Test func usesTheOfficialCommandOnlyWhenAsked() async throws {
    try await inSampleFolder { root in
      _ = await command(answer: "yes").run(["clean", path(root, "cache"), "--official"])
      #expect(asked.value.map(\.method) == [.officialCommand])
    }
  }

  @Test func saysTheCommandIsMissingAndShowsTheTrashInstead() async throws {
    try await inSampleFolder(isInstalled: false) { root in
      _ = await command(answer: "yes").run(["clean", path(root, "cache"), "--official"])
      #expect(output.value.contains("    The npm command wasn't found."))
      #expect(output.value.contains("    Will be moved to the Trash."))
      #expect(asked.value.map(\.method) == [.trash])
    }
  }

  @Test func neverDeletesThroughTheMCPServer() async throws {
    try await inSampleFolder { root in
      let server = MCPServer(root: root)
      let list = await server.reply(to: #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#) ?? ""
      #expect(list.contains("scan_folder") && list.contains("explain_folder"))
      let call = #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"clean","arguments":{}}}"#
      #expect(await server.reply(to: call)?.contains("Unknown tool") == true)
      #expect(asked.value.isEmpty)
    }
  }

  @Test func theMCPServerStaysInsideItsRoot() async throws {
    try await inSampleFolder { root in
      let inner = root.appending(path: "other")
      try FileManager.default.createSymbolicLink(at: inner.appending(path: "out"), withDestinationURL: root)
      let server = MCPServer(root: inner)
      for outside in [path(root, "cache"), path(inner, "out"), path(inner, "../cache")] {
        let call = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","#
          + #""params":{"name":"scan_folder","arguments":{"path":"\#(outside)"}}}"#
        #expect(await server.reply(to: call)?.contains(#""isError":true"#) == true, "\(outside)")
      }
    }
  }

  @Test func answersTheHandshakeAndStaysQuietOnNotifications() async {
    let server = MCPServer(root: URL(filePath: "/tmp"))
    let hello = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#
    #expect(await server.reply(to: hello)?.contains("2025-06-18") == true)
    #expect(await server.reply(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
    #expect(await server.reply(to: "{")?.contains("-32700") == true)
  }
}
