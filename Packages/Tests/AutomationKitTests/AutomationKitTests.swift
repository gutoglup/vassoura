@testable import AutomationKit
import CleanKit
import Dependencies
import Foundation
import RulesKit
import ScanKit
import Testing

private var calendar: Calendar {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = .gmt
  return calendar
}

/// Thursday, 24 December 2026.
private func time(_ hour: Int, day: Int = 24) -> Date {
  calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)) ?? .distantPast
}

struct AutomationPolicyTests {
  @Test func isOffUntilTurnedOn() {
    let policy = AutomationPolicy()
    #expect(!policy.isEnabled)
    #expect(!policy.isDue(at: time(3), lastRun: nil, calendar: calendar))
    #expect(policy.summary(runsCommands: true).hasPrefix("Nothing."))
  }

  @Test func runsOnceAtTheChosenTime() {
    var policy = AutomationPolicy()
    policy.isEnabled = true
    #expect(!policy.isDue(at: time(1), lastRun: nil, calendar: calendar))
    #expect(policy.isDue(at: time(3), lastRun: nil, calendar: calendar))
    #expect(policy.isDue(at: time(5), lastRun: time(3, day: 23), calendar: calendar))
    #expect(!policy.isDue(at: time(5), lastRun: time(3), calendar: calendar))
    // A Mac that wakes in the afternoon doesn't clean then.
    #expect(!policy.isDue(at: time(14), lastRun: nil, calendar: calendar))
  }

  @Test func followsTheChosenNights() {
    var policy = AutomationPolicy()
    policy.isEnabled = true
    policy.frequency = .saturdayNight
    #expect(!policy.isDue(at: time(3), lastRun: nil, calendar: calendar))
    #expect(policy.isDue(at: time(3, day: 27), lastRun: nil, calendar: calendar))
    policy.frequency = .weeknights
    #expect(policy.isDue(at: time(3), lastRun: nil, calendar: calendar))
    #expect(!policy.isDue(at: time(3, day: 26), lastRun: nil, calendar: calendar))
  }

  @Test func announcesTheNextRun() {
    var policy = AutomationPolicy()
    #expect(policy.nextRun(after: time(1), calendar: calendar) == nil)
    policy.isEnabled = true
    #expect(policy.nextRun(after: time(1), calendar: calendar) == time(3))
    #expect(policy.nextRun(after: time(3), calendar: calendar) == time(3, day: 25))
    policy.frequency = .saturdayNight
    #expect(policy.nextRun(after: time(1), calendar: calendar) == time(3, day: 27))
  }

  @Test func promisesNoCommandsWhenTheAppCannotRunThem() {
    var policy = AutomationPolicy()
    policy.isEnabled = true
    #expect(policy.summary(runsCommands: true).contains("official command"))
    let summary = policy.summary(runsCommands: false)
    #expect(!summary.contains("official command"))
    #expect(summary.contains("to the Trash"))
  }

  @Test func saysWhatWillHappen() {
    var policy = AutomationPolicy()
    policy.isEnabled = true
    policy[.runnerLogs].isOn = false
    #expect(policy.summary(runsCommands: true).hasPrefix(
      """
      Every night at \(AutomationPolicy.time(3)), Vassoura cleans Xcode build output over 40 GB and package \
      downloads over 10 GB.
      """
    ))
  }
}

/// The cleaner is a fake: these tests see what it is asked, and nothing is removed.
struct NightlyRunTests {
  private let asked = LockIsolated<[CleanItem]>([])
  private let recorded = LockIsolated<[AutomationRun]>([])

  private func run(
    enabled: Bool = true,
    runnerBusy: Bool = false,
    hasAccess: Bool = true,
    gigabytes: Int64 = 100,
    status: FolderVerdict.Status = .canSweep,
    isInstalled: Bool = true,
    change: (inout AutomationPolicy) -> Void = { _ in }
  ) async throws -> NightlyRun.Result {
    var settings = AutomationSettings()
    settings.policy.isEnabled = enabled
    change(&settings.policy)
    let initial = settings
    let saved = LockIsolated(initial)

    var cleaner = CleanClient()
    cleaner.runnerJob = { runnerBusy }
    cleaner.canRun = { _ in isInstalled }
    cleaner.clean = { items in
      asked.withValue { $0 += items }
      return AsyncStream { continuation in
        for item in items { continuation.yield(CleanOutcome(item: item)) }
        continuation.finish()
      }
    }
    let ids = [
      "DerivedData": "xcode.derived-data", "npm": "npm.cache", "_diag": "runner.diag",
      "Archives": "xcode.archives", "Devices": "simulators.devices", "node_modules": "",
    ]
    var rules = RulesClient()
    rules.verdict = { url in
      guard let id = ids[url.lastPathComponent], !id.isEmpty else { return .unrecognized }
      var verdict = FolderVerdict.unrecognized
      verdict.ruleID = id
      verdict.status = status
      return verdict
    }
    let root = URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory)
    var index = ScanIndexClient()
    index.load = {
      IndexedScan(root: root, finishedAt: time(1), totalBytes: 0, unreadableCount: 0, folders: [])
    }
    index.find = { visit in
      ids.keys.sorted().compactMap { name in
        visit([name]) == .take
          ? FoundFolder(path: [name], totalBytes: 0, lastModified: nil, lastAccessed: nil)
          : nil
      }
    }
    return try await NightlyRun(
      store: AutomationStore(load: { saved.value }, save: { saved.setValue($0) }),
      openFolders: { hasAccess }, cleaner: cleaner, rules: rules, scanIndex: index,
      record: { run in recorded.withValue { $0.append(run) } },
      size: { _ in gigabytes * 1_000_000_000 }, now: { time(3) }, calendar: calendar
    ).run()
  }

  @Test func cleansOnlyWhatTheCategoriesCoverAndNeverForGood() async throws {
    _ = try await run()
    #expect(asked.value.map(\.folder.lastPathComponent) == ["DerivedData", "npm", "_diag"])
    #expect(asked.value.map(\.method) == [.trash, .officialCommand, .trash])
    #expect(!asked.value.contains { $0.method == .deletePermanently })
  }

  @Test func movesToTheTrashWhenTheCommandIsNotInstalled() async throws {
    _ = try await run(isInstalled: false)
    #expect(asked.value.map(\.method) == [.trash, .trash, .trash])
  }

  @Test func neverDeletesWhenItIsOffOrARunnerJobIsInProgress() async throws {
    #expect(try await run(enabled: false) == .notDue)
    #expect(try await run(runnerBusy: true) == .runnerBusy)
    #expect(asked.value.isEmpty)
  }

  @Test func neverDeletesWithoutAccessToAnyFolder() async throws {
    #expect(try await run(hasAccess: false) == .noAccess)
    #expect(asked.value.isEmpty)
    #expect(recorded.value.isEmpty)
  }

  @Test func neverDeletesBelowTheLimitOrWithTheRuleOff() async throws {
    _ = try await run(gigabytes: 1) { $0[.runnerLogs].isOn = false }
    #expect(asked.value.isEmpty)
  }

  @Test(arguments: [FolderVerdict.Status.review, .protected])
  func neverDeletesWhatIsNotSafeToSweep(status: FolderVerdict.Status) async throws {
    _ = try await run(status: status)
    #expect(asked.value.isEmpty)
  }

  @Test func recordsTheRunForTheReport() async throws {
    _ = try await run()
    let entry = try #require(recorded.value.first)
    #expect(!entry.skippedForRunner)
    #expect(entry.used["runnerLogs"] == 100_000_000_000)
    #expect(entry.simulatorBytes == 100_000_000_000)
  }

  @Test func recordsANightSkippedForARunnerJob() async throws {
    _ = try await run(runnerBusy: true)
    #expect(recorded.value.map(\.skippedForRunner) == [true])
  }

  @Test func addsUpTheLastSevenDays() {
    let removal = AutomationRun.Removal(name: "npm", freedBytes: 5, trashedBytes: 2)
    let runs = [
      AutomationRun(date: time(3, day: 10), removals: [removal]),
      AutomationRun(date: time(3, day: 20), skippedForRunner: true),
      AutomationRun(date: time(3, day: 22), removals: [removal, removal], used: ["runnerLogs": 1]),
      AutomationRun(date: time(3, day: 23)),
    ]

    let report = WeeklyReport(runs: runs, now: time(12), calendar: calendar)

    #expect(report.freedBytes == 10)
    #expect(report.trashedBytes == 4)
    #expect(report.skippedNights == 1)
    #expect(report.nights.count == 2)
    #expect(report.latest?.date == time(3, day: 23))
  }

  @Test func keepsTheRunLogShort() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "vassoura-runs-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    let log = RunLog(file: file)
    #expect(log.load().isEmpty)
    for _ in 0...RunLog.limit { try log.append(AutomationRun(date: time(3))) }
    #expect(log.load().count == RunLog.limit)
  }

  @Test func aDamagedSettingsFileReadsAsOff() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "vassoura-auto-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    try Data("{".utf8).write(to: file)
    #expect(!AutomationStore.file(file).load().policy.isEnabled)
  }
}
