import Foundation
import RulesKit

/// A job the hooks left a note about.
public struct RunnerJob: Equatable, Identifiable, Sendable {
  public var id: String
  public var repository: String
  public var startedAt: Date
  /// `nil` while it runs, or when the runner stopped before the end.
  public var endedAt: Date?

  public init(id: String, repository: String, startedAt: Date, endedAt: Date? = nil) {
    self.id = id
    self.repository = repository
    self.startedAt = startedAt
    self.endedAt = endedAt
  }
}

/// The jobs of one repository.
public struct RepositoryJobs: Equatable, Identifiable, Sendable {
  public var repository: String
  public var count: Int
  public var lastStartedAt: Date
  public var id: String { repository }

  public init(repository: String, count: Int, lastStartedAt: Date) {
    self.repository = repository
    self.count = count
    self.lastStartedAt = lastStartedAt
  }

  /// Most recent first.
  public static func grouped(_ jobs: [RunnerJob]) -> [Self] {
    Dictionary(grouping: jobs, by: \.repository)
      .map { repository, jobs in
        Self(repository: repository, count: jobs.count, lastStartedAt: jobs.map(\.startedAt).max() ?? .distantPast)
      }
      .sorted { $0.lastStartedAt > $1.lastStartedAt }
  }
}

/// The two scripts the runner calls, and the file they write to. They only
/// leave a note: they never remove anything and never fail a job.
public struct JobHooks: Sendable {
  public var folder: URL

  public init(folder: URL) {
    self.folder = folder
  }

  /// Outside the runner folder, as GitHub asks.
  public static let standard = Self(
    folder: HomeFolder.real.appending(path: ".vassoura", directoryHint: .isDirectory)
  )

  public var scripts: URL { folder.appending(path: "hooks", directoryHint: .isDirectory) }
  var log: URL { folder.appending(path: "jobs.log") }
  private var started: URL { scripts.appending(path: "job-started.sh") }
  private var completed: URL { scripts.appending(path: "job-completed.sh") }

  /// The lines for the runner's `.env` file.
  public var environment: String {
    """
    ACTIONS_RUNNER_HOOK_JOB_STARTED=\(started.path(percentEncoded: false))
    ACTIONS_RUNNER_HOOK_JOB_COMPLETED=\(completed.path(percentEncoded: false))
    """
  }

  /// Creates the scripts when pasted into Terminal. The sandboxed app shows it
  /// instead of writing files that another program runs.
  public var setupCommand: String {
    let quoted = { (url: URL) in
      "'" + url.path(percentEncoded: false).replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
    let files = [(started, "started"), (completed, "completed")].map { url, event in
      "cat > \(quoted(url)) <<'VASSOURA'\n\(script(event))VASSOURA"
    }
    return (["mkdir -p \(quoted(scripts))"] + files + ["chmod +x \(quoted(started)) \(quoted(completed))"])
      .joined(separator: "\n")
  }

  public var areCreated: Bool {
    [started, completed].allSatisfy { FileManager.default.isExecutableFile(atPath: $0.path(percentEncoded: false)) }
  }

  func script(_ event: String) -> String {
    let path = log.path(percentEncoded: false).replacingOccurrences(of: "'", with: "'\\''")
    return """
      #!/bin/bash
      # Written by Vassoura. Leaves a note and nothing else; it never fails a job.
      set +e
      printf '%s\\t%s\\t%s\\t%s\\n' \(event) "$(date +%s)" "$GITHUB_REPOSITORY" \\
        "$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT-$GITHUB_JOB-$RUNNER_NAME" >> '\(path)' 2>/dev/null
      exit 0

      """
  }

  public func create() throws {
    try FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: true)
    for (url, event) in [(started, "started"), (completed, "completed")] {
      try Data(script(event).utf8).write(to: url, options: .atomic)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path(percentEncoded: false))
    }
  }

  public func jobs() -> [RunnerJob] {
    Self.jobs(log: (try? String(contentsOf: log, encoding: .utf8)) ?? "")
  }

  /// Lines that don't read as a note are skipped.
  static func jobs(log: String) -> [RunnerJob] {
    var jobs: [RunnerJob] = []
    for line in log.split(separator: "\n") {
      let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
      guard fields.count == 4, let seconds = TimeInterval(fields[1]) else { continue }
      let date = Date(timeIntervalSince1970: seconds)
      if fields[0] == "started" {
        jobs.append(RunnerJob(id: "\(fields[3])@\(fields[1])", repository: fields[2], startedAt: date))
      } else if fields[0] == "completed",
        let index = jobs.lastIndex(where: { $0.endedAt == nil && $0.id.hasPrefix(fields[3] + "@") }) {
        jobs[index].endedAt = date
      }
    }
    return jobs
  }
}
