import Foundation
import LogKit
import Synchronization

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
    "go.modcache": Self(name: "go", arguments: ["clean", "-modcache"]),
    "go.build": Self(name: "go", arguments: ["clean", "-cache"]),
    "pip.cache": Self(name: "pip", arguments: ["cache", "purge"]),
    "uv.cache": Self(name: "uv", arguments: ["cache", "clean"]),
    "huggingface.hub": Self(name: "hf", arguments: ["cache", "prune"]),
  ]
}

/// Runs an official command as the person, never as root.
struct CommandRunner: Sendable {
  /// Returns when the command has ended. It is ended early when it takes too
  /// long, or when `isStopRequested` answers yes.
  var run: @Sendable (_ command: OfficialCommand, _ isStopRequested: @Sendable () -> Bool) throws(CleanRefusal) -> Void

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

  /// Long enough for a large prune, short enough that a hung tool is noticed.
  static let timeLimit = Duration.seconds(10 * 60)

  static func live(
    home: URL, folders: [String] = searchPath, timeLimit: Duration = timeLimit, grace: Duration = .seconds(3)
  ) -> Self {
    Self { command, isStopRequested throws(CleanRefusal) in
      let found = isSandboxed ? nil : executable(for: command, in: folders)
      guard let found else { throw .commandNotFound(command.name) }
      guard !isStopRequested() else { throw .commandStopped(command.name) }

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
      let errors = Pipe()
      process.standardError = errors
      let tail = ErrorTail(errors.fileHandleForReading)
      do {
        try process.run()
      } catch {
        ModuleLog.cleanup.failure("An official command couldn't be started", error)
        throw .commandFailed(command.name)
      }

      // `SuspendingClock`: time the Mac spends asleep doesn't count.
      let deadline = SuspendingClock.now + timeLimit
      while process.isRunning {
        tail.read()
        let isStopped = isStopRequested()
        if isStopped || SuspendingClock.now >= deadline {
          end(process, grace: grace, reading: tail)
          if isStopped { throw .commandStopped(command.name) }
          ModuleLog.cleanup.failure("An official command ran out of time")
          throw .commandTimedOut(command.name, output: tail.lines(home: home))
        }
        Thread.sleep(forTimeInterval: 0.05)
      }
      tail.read()
      guard process.terminationReason == .exit, process.terminationStatus == 0 else {
        ModuleLog.cleanup.failure("An official command failed", code: process.terminationStatus)
        throw .commandFailed(command.name, output: tail.lines(home: home))
      }
    }
  }

  /// Asks the command and what it started to quit, then makes them. `brew` and
  /// `npm` work through child processes, which would otherwise go on removing.
  private static func end(_ process: Process, grace: Duration, reading tail: ErrorTail) {
    let id = process.processIdentifier
    // `Process` gives the child a group of its own. Without one, a negative
    // number would not mean the command.
    let target = getpgid(id) == id ? -id : id
    kill(target, SIGTERM)
    let deadline = SuspendingClock.now + grace
    while kill(target, 0) == 0, SuspendingClock.now < deadline {
      tail.read()
      Thread.sleep(forTimeInterval: 0.05)
    }
    kill(target, SIGKILL)
    tail.read()
  }
}

/// Ends the official command in progress. Items that run no command are not
/// affected: they are left to finish.
final class CommandStop: Sendable {
  private let count = Mutex(0)

  func stop() { count.withLock { $0 += 1 } }

  /// Answers yes once `stop` is called after this.
  func watch() -> @Sendable () -> Bool {
    let start = count.withLock { $0 }
    return { self.count.withLock { $0 } != start }
  }
}
