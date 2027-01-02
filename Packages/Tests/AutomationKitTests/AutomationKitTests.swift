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
    #expect(policy.summary(runsCommands: true) == String(localized: .automationSummaryOff))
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
    policy[.runnerLogs].isOn = false
    let when = String(localized: .automationFrequencyEveryNight)
    let time = AutomationPolicy.time(policy.hour)
    let list = twoGroups(of: policy)
    #expect(
      policy.summary(runsCommands: true)
        == String(localized: .automationSummaryCleans(when: when, time: time, list: list))
    )
    #expect(
      policy.summary(runsCommands: false)
        == String(localized: .automationSummaryMovesToTrash(when: when, time: time, list: list))
    )
  }

  @Test func saysWhatWillHappen() {
    var policy = AutomationPolicy()
    policy.isEnabled = true
    policy[.runnerLogs].isOn = false
    let summary = policy.summary(runsCommands: true)
    // A lookup that fails shows the key, or only the arguments.
    #expect(!summary.contains("automation."))
    #expect(summary.contains("40 GB"))
    #expect(summary.contains("10 GB"))
    #expect(summary.contains(AutomationPolicy.time(3)))
  }

  /// The groups that stay on once the runner logs are off, as the summary lists them.
  private func twoGroups(of policy: AutomationPolicy) -> String {
    let builds = String(localized: .automationSummaryOverLimit(
      name: String(localized: .automationCategoryXcodeBuildTitle), limit: policy[.xcodeBuild].overGB
    ))
    let downloads = String(localized: .automationSummaryOverLimit(
      name: String(localized: .automationSummaryPackageDownloads), limit: policy[.packageDownloads].overGB
    ))
    return String(localized: .automationSummaryList(list: builds, last: downloads))
  }
}

/// The cleaner is a fake: these tests see what it is asked, and nothing is removed.
struct NightlyRunTests {
  private let asked = LockIsolated<[CleanItem]>([])
  private let recorded = LockIsolated<[AutomationRun]>([])

  /// What a folder moved to the Trash looks like once the cleaner has done it.
  private static func outcome(of item: CleanItem) -> CleanOutcome {
    var outcome = CleanOutcome(item: item)
    if item.method == .trash {
      outcome.trashed = TrashedItem(
        trashPath: "/tmp/fake-trash/" + item.folder.lastPathComponent, device: 7, fileID: 42)
    }
    return outcome
  }

  private func run(
    enabled: Bool = true,
    runnerBusy: Bool = false,
    hasAccess: Bool = true,
    gigabytes: Int64 = 100,
    status: FolderVerdict.Status = .canSweep,
    isInstalled: Bool = true,
    keptUnreadable: Bool = false,
    kept: [String] = [],
    change: (inout AutomationPolicy) -> Void = { _ in }
  ) async throws -> NightlyRun.Result {
    let keptFile = FileManager.default.temporaryDirectory.appending(path: "kept-\(UUID().uuidString).json")
    let keptText = keptUnreadable ? "not a list" : "[" + kept.map { "\"\($0)\"" }.joined(separator: ",") + "]"
    try keptText.write(to: keptFile, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: keptFile) }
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
        for item in items { continuation.yield(Self.outcome(of: item)) }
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
      openFolders: { hasAccess }, cleaner: cleaner, kept: KeptFolders(file: keptFile), rules: rules,
      scanIndex: index,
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

  @Test func keepsWhereAFolderWentToTheTrashForPutBack() async throws {
    _ = try await run(isInstalled: false)
    let removals = recorded.value.flatMap(\.removals)
    #expect(removals.count == 3)
    for (removal, item) in zip(removals, asked.value) {
      #expect(removal.path == item.folder.path(percentEncoded: false))
      #expect(removal.trashed?.trashPath == "/tmp/fake-trash/" + item.folder.lastPathComponent)
    }
  }

  @Test func neverDeletesWhenItIsOffOrARunnerJobIsInProgress() async throws {
    #expect(try await run(enabled: false) == .notDue)
    #expect(try await run(runnerBusy: true) == .runnerBusy)
    #expect(asked.value.isEmpty)
  }

  @Test func neverDeletesWhenTheKeptListCannotBeRead() async throws {
    #expect(try await run(keptUnreadable: true) == .keptUnreadable)
    #expect(asked.value.isEmpty)
    #expect(recorded.value.map(\.skippedForKept) == [true])
  }

  @Test func neverDeletesAKeptFolderInTheScheduledCleanup() async throws {
    _ = try await run(kept: ["/tmp/fake-home/npm"])
    #expect(asked.value.map(\.folder.lastPathComponent) == ["DerivedData", "_diag"])
    #expect(!asked.value.contains { $0.folder.lastPathComponent == "npm" })
    #expect(recorded.value.flatMap(\.removals).allSatisfy { $0.name != "npm" })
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

struct AutomationRunRemovalTests {
  @Test func readsRemovalsSavedBeforeThePutBackFields() throws {
    let old = #"{"name":"npm","freedBytes":5,"trashedBytes":2}"#
    let removal = try JSONDecoder().decode(AutomationRun.Removal.self, from: Data(old.utf8))
    #expect(removal.name == "npm")
    #expect(removal.path == nil)
    #expect(removal.trashed == nil)
  }

  @Test func keepsThePlaceAndTheTrashIdentity() throws {
    let trashed = TrashedItem(trashPath: "/Users/me/.Trash/build", device: 7, fileID: 42)
    let removal = AutomationRun.Removal(name: "build", path: "/Users/me/app/build", trashed: trashed)
    let back = try JSONDecoder().decode(AutomationRun.Removal.self, from: JSONEncoder().encode(removal))
    #expect(back == removal)
  }
}
