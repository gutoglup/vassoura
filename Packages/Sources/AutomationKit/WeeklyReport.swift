import CleanKit
import Foundation
import LogKit

/// What one scheduled cleanup did, kept for the weekly report.
public struct AutomationRun: Codable, Equatable, Sendable {
  public struct Removal: Codable, Equatable, Sendable {
    public var name: String
    /// The official command that was run. `nil` for a folder moved to the Trash.
    public var command: String?
    public var freedBytes: Int64
    public var trashedBytes: Int64
    /// Where the folder was before it went to the Trash. `nil` for a command, and
    /// for runs saved before this existed: Put Back needs both fields.
    public var path: String?
    public var trashed: TrashedItem?

    public init(
      name: String, command: String? = nil, freedBytes: Int64 = 0, trashedBytes: Int64 = 0,
      path: String? = nil, trashed: TrashedItem? = nil
    ) {
      self.name = name
      self.command = command
      self.freedBytes = freedBytes
      self.trashedBytes = trashedBytes
      self.path = path
      self.trashed = trashed
    }
  }

  public var date: Date
  public var skippedForRunner: Bool
  /// The run did not start because the list of kept folders can't be read.
  /// Optional so reports saved before this existed still decode.
  public var skippedForKept: Bool?
  public var removals: [Removal]
  /// Bytes each category held when the run ended, by its raw value.
  public var used: [String: Int64]
  /// Simulators are never automated, but the report shows what they hold.
  public var simulatorBytes: Int64?

  public init(
    date: Date, skippedForRunner: Bool = false, skippedForKept: Bool? = nil, removals: [Removal] = [],
    used: [String: Int64] = [:], simulatorBytes: Int64? = nil
  ) {
    self.date = date
    self.skippedForRunner = skippedForRunner
    self.skippedForKept = skippedForKept
    self.removals = removals
    self.used = used
    self.simulatorBytes = simulatorBytes
  }
}

/// The last seven days of scheduled cleanups.
public struct WeeklyReport: Equatable, Sendable {
  public var start: Date
  public var end: Date
  /// Runs with something to tell, oldest first.
  public var nights: [AutomationRun]
  public var freedBytes: Int64
  public var trashedBytes: Int64
  public var skippedNights: Int
  /// The last run that measured the categories.
  public var latest: AutomationRun?

  public init(runs: [AutomationRun], now: Date, calendar: Calendar) {
    end = now
    start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
    let week = runs.filter { [start] in $0.date >= start && $0.date <= now }.sorted { $0.date < $1.date }
    nights = week.filter { $0.skippedForRunner || !$0.removals.isEmpty }
    let removals = week.flatMap(\.removals)
    freedBytes = removals.reduce(0) { $0 + $1.freedBytes }
    trashedBytes = removals.reduce(0) { $0 + $1.trashedBytes }
    skippedNights = week.filter(\.skippedForRunner).count
    latest = week.last { !$0.skippedForRunner }
  }
}

/// The runs, newest last. A file that is missing or damaged reads as none.
struct RunLog: Sendable {
  /// Enough for a couple of months of nights.
  static let limit = 60

  var file: URL

  static var live: Self {
    Self(file: URL.applicationSupportDirectory.appending(path: "Vassoura/automation-runs.json"))
  }

  func load() -> [AutomationRun] {
    do {
      return try JSONDecoder().decode([AutomationRun].self, from: Data(contentsOf: file))
    } catch {
      ModuleLog.automation.readFailure("The list of scheduled runs couldn't be read", error)
      return []
    }
  }

  func append(_ run: AutomationRun) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
    )
    try JSONEncoder().encode(Array((load() + [run]).suffix(Self.limit))).write(to: file, options: .atomic)
  }
}
