import Foundation
import LogKit

/// A Model Context Protocol server over standard input and output, one JSON
/// message per line. It offers read-only tools: a model can look, and only a
/// person can clean.
struct MCPServer: Sendable {
  static let protocolVersions = ["2024-11-05", "2025-03-26", "2025-06-18"]

  /// Nothing outside this folder is read.
  let root: URL

  /// The answer to one message, or `nil` when none is due.
  func reply(to line: String) async -> String? {
    guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
    guard let message = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
      return Self.failure(NSNull(), -32700, "Parse error")
    }
    // Notifications carry no id and get no answer.
    guard let id = message["id"], let method = message["method"] as? String else { return nil }
    let parameters = message["params"] as? [String: Any] ?? [:]

    switch method {
    case "initialize":
      let asked = parameters["protocolVersion"] as? String ?? ""
      let version = Self.protocolVersions.contains(asked) ? asked : Self.protocolVersions.last ?? ""
      return Self.success(id, [
        "protocolVersion": version,
        "capabilities": ["tools": [String: Any]()],
        "serverInfo": ["name": "vassoura", "version": "0.1.0"],
      ])
    case "ping":
      return Self.success(id, [:])
    case "tools/list":
      return Self.success(id, ["tools": Self.tools])
    case "tools/call":
      return await call(id, parameters)
    default:
      return Self.failure(id, -32601, "Method not found")
    }
  }

  private func call(_ id: Any, _ parameters: [String: Any]) async -> String {
    let arguments = parameters["arguments"] as? [String: Any] ?? [:]
    let name = parameters["name"] as? String
    guard name == "scan_folder" || name == "explain_folder" else {
      return Self.failure(id, -32602, "Unknown tool")
    }
    let path = arguments["path"] as? String ?? root.path(percentEncoded: false)
    guard let folder = Command.folder(path), isInsideRoot(folder) else {
      return Self.result(id, "Not a folder inside \(root.path(percentEncoded: false)).", isError: true)
    }
    if name == "explain_folder" {
      return Self.result(id, Command.json(await Inspector.explain(folder)))
    }
    do {
      let limit = min(max(arguments["limit"] as? Int ?? 20, 1), 100)
      return Self.result(id, Command.json(try await Inspector.report(folder, limit: limit)))
    } catch {
      ModuleLog.command.failure("The scan failed", error)
      return Self.result(id, "The folder couldn't be scanned.", isError: true)
    }
  }

  /// Links are followed first, so none leads out of the root.
  private func isInsideRoot(_ folder: URL) -> Bool {
    let inside = folder.resolvingSymlinksInPath().pathComponents
    return inside.starts(with: root.resolvingSymlinksInPath().pathComponents)
  }

  private static var tools: [[String: Any]] {
    let path: [String: Any] = ["type": "string", "description": "Absolute path, or one starting with ~/."]
    return [
      [
        "name": "scan_folder",
        "description": "Measure a folder and say what takes up space, and which folders are safe to clean. Read only.",
        "inputSchema": [
          "type": "object",
          "properties": ["path": path, "limit": ["type": "integer", "description": "Folders per list, 1 to 100."]],
        ],
        "annotations": ["readOnlyHint": true],
      ],
      [
        "name": "explain_folder",
        "description": "Say what a folder is, whether it is safe to clean and how it comes back. Read only.",
        "inputSchema": ["type": "object", "properties": ["path": path], "required": ["path"]],
        "annotations": ["readOnlyHint": true],
      ],
    ]
  }

  private static func result(_ id: Any, _ text: String, isError: Bool = false) -> String {
    success(id, ["content": [["type": "text", "text": text]], "isError": isError])
  }

  private static func success(_ id: Any, _ result: [String: Any]) -> String {
    encode(["jsonrpc": "2.0", "id": id, "result": result])
  }

  private static func failure(_ id: Any, _ code: Int, _ message: String) -> String {
    encode(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]])
  }

  private static func encode(_ object: [String: Any]) -> String {
    let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
    return data.flatMap { String(bytes: $0, encoding: .utf8) } ?? "{}"
  }
}
