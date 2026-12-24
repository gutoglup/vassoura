import Foundation

/// A self-hosted GitHub Actions runner installed on this Mac.
public struct Runner: Equatable, Sendable {
  public var folder: URL
  public var name: String
  public var repositoryURL: String
  public var workFolder: URL

  public init(folder: URL, name: String, repositoryURL: String, workFolder: URL) {
    self.folder = folder
    self.name = name
    self.repositoryURL = repositoryURL
    self.workFolder = workFolder
  }

  private struct Settings: Decodable {
    var agentName: String?
    var gitHubUrl: String?
    var workFolder: String?
  }

  /// Reads the `.runner` file the runner writes when it is configured.
  public static func read(_ folder: URL) -> Self? {
    guard var data = try? Data(contentsOf: folder.appending(path: ".runner")) else { return nil }
    let byteOrderMark = Data([0xEF, 0xBB, 0xBF])
    if data.starts(with: byteOrderMark) { data = data.dropFirst(byteOrderMark.count) }
    guard let settings = try? JSONDecoder().decode(Settings.self, from: data) else { return nil }
    let work = settings.workFolder ?? "_work"
    return Self(
      folder: folder,
      name: settings.agentName ?? folder.lastPathComponent,
      repositoryURL: settings.gitHubUrl ?? "",
      workFolder: work.hasPrefix("/")
        ? URL(filePath: work, directoryHint: .isDirectory)
        : folder.appending(path: work, directoryHint: .isDirectory)
    )
  }

  /// The runner folder of a `Runner.Listener` command line, when it has a full path.
  public static func folder(ofCommand command: String) -> URL? {
    // The runner updates itself into `bin.<version>` and links `bin` to it.
    guard let match = command.firstMatch(of: /^(\/.+?)\/bin(\.[0-9.]+)?\/Runner\.Listener( |$)/) else {
      return nil
    }
    return URL(filePath: String(match.1), directoryHint: .isDirectory)
  }
}

/// What a runner takes up, in bytes.
public struct RunnerUsage: Equatable, Sendable {
  /// Checkouts and build output: the work folder without the tools.
  public var work: Int64
  /// Toolchains the workflows installed (`_work/_tool`).
  public var tools: Int64
  public var logs: Int64

  public init(work: Int64 = 0, tools: Int64 = 0, logs: Int64 = 0) {
    self.work = work
    self.tools = tools
    self.logs = logs
  }
}
