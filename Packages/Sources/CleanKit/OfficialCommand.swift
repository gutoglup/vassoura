import Foundation

/// The cleanup commands Vassoura knows how to run. The list is fixed in code:
/// text from a rules file is shown to the person, never executed.
public struct OfficialCommand: Equatable, Sendable {
  public let name: String
  public let arguments: [String]

  /// The command for a folder matched by this rule, if there is one.
  public static func forRule(_ ruleID: String?) -> Self? {
    ruleID.flatMap { byRule[$0] }
  }

  /// As it would be typed.
  public var line: String {
    ([name] + arguments).joined(separator: " ")
  }

  /// As the person is asked to type it. Docker is left to ask before pruning.
  public var lineToType: String {
    name == "docker" ? ([name] + arguments.filter { $0 != "--force" }).joined(separator: " ") : line
  }

  static let byRule: [String: Self] = [
    "simulators.devices": Self(name: "xcrun", arguments: ["simctl", "delete", "unavailable"]),
    "npm.cache": Self(name: "npm", arguments: ["cache", "clean", "--force"]),
    "pnpm.store": Self(name: "pnpm", arguments: ["store", "prune"]),
    "yarn.cache": Self(name: "yarn", arguments: ["cache", "clean"]),
    "cocoapods.cache": Self(name: "pod", arguments: ["cache", "clean", "--all"]),
    "homebrew.cache": Self(name: "brew", arguments: ["cleanup"]),
    "docker.data": Self(name: "docker", arguments: ["system", "prune", "--force"]),
  ]
}

/// Runs an official command as the person, never as root.
struct CommandRunner: Sendable {
  var run: @Sendable (_ command: OfficialCommand) throws(CleanRefusal) -> Void

  static let searchPath = ["/usr/bin", "/opt/homebrew/bin", "/usr/local/bin", "/bin"]

  /// Where the command is, if it is in one of the fixed folders.
  ///
  /// Version managers (nvm, Volta, asdf, mise) are left out on purpose: their
  /// folders are chosen per project, and nothing outside this list may decide
  /// which program runs. Without the command, the Trash is offered instead.
  static func executable(for command: OfficialCommand, in folders: [String] = searchPath) -> String? {
    folders.map { "\($0)/\(command.name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  /// Whether the tool is there at all. In the App Sandbox macOS still shows the
  /// file, but answers that it can't be run.
  static func isInstalled(_ command: OfficialCommand, in folders: [String] = searchPath) -> Bool {
    folders.contains { FileManager.default.fileExists(atPath: "\($0)/\(command.name)") }
  }

  /// The App Store edition runs no command.
  static var isSandboxed: Bool {
    ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
  }

  static func live(home: URL) -> Self {
    Self { command throws(CleanRefusal) in
      let found = isSandboxed ? nil : executable(for: command)
      guard let found else { throw .commandNotFound(command.name) }

      let process = Process()
      process.executableURL = URL(filePath: found)
      process.arguments = command.arguments
      // Away from any project, whose settings could pick another program.
      process.currentDirectoryURL = URL(filePath: "/")
      process.environment = [
        "HOME": home.path(percentEncoded: false), "PATH": searchPath.joined(separator: ":"),
      ]
      process.standardInput = FileHandle.nullDevice
      process.standardOutput = FileHandle.nullDevice
      process.standardError = FileHandle.nullDevice
      do {
        try process.run()
      } catch {
        throw .commandFailed(command.name)
      }
      process.waitUntilExit()
      guard process.terminationStatus == 0 else { throw .commandFailed(command.name) }
    }
  }
}
