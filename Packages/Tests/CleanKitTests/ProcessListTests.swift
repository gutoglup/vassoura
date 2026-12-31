import AppKit
@testable import CleanKit
import Foundation
import os
import Testing

private let myID: uid_t = 501

private func list(_ entries: [ProcessList.Entry]?) -> ProcessList {
  ProcessList(entries: { entries }, userID: myID)
}

private func entry(_ name: String, _ command: String?, user: uid_t = myID) -> ProcessList.Entry {
  ProcessList.Entry(userID: user, name: name, command: command)
}

struct ProcessListTests {
  @Test func matchesTheCommandLine() {
    let processes = list([entry("java", "java org.gradle.launcher.daemon.bootstrap.GradleDaemon 9.0")])
    #expect(processes.isRunning("GradleDaemon"))
    #expect(!processes.isRunning("xcodebuild"))
  }

  @Test func matchesAnotherUsersProcessByName() {
    let processes = list([entry("zsh", "zsh"), entry("Runner.Worker", nil, user: 502)])
    #expect(processes.isRunning("Runner\\.Worker"))
  }

  @Test func countsAsRunningWhenNothingCanBeListed() {
    #expect(list(nil).isRunning("xcodebuild"))
  }

  @Test func countsAsRunningWhenCommandLinesAreWithheld() {
    #expect(list([entry("java", nil), entry("zsh", nil)]).isRunning("GradleDaemon"))
  }

  @Test func keepsTheGuardedRuleWhenInDoubt() {
    let apps = RunningApps.live(processes: list(nil))
    #expect(apps.owner("gradle.cache") == "Gradle")
  }

  @Test func vsCodeHoldsBackItsInstallersOnlyWhileOpen() {
    let isOpen = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.microsoft.VSCode").isEmpty
    let apps = RunningApps.live(processes: list([entry("zsh", "zsh")]))
    #expect(apps.owner("vscode.extension-installers") == (isOpen ? "VS Code" : nil))
  }

  @Test func aSnapshotListsTheProcessesOnce() {
    let listings = OSAllocatedUnfairLock(initialState: 0)
    let processes = ProcessList(
      entries: {
        listings.withLock { $0 += 1 }
        return [entry("zsh", "zsh")]
      },
      userID: myID
    )
    let apps = RunningApps.live(processes: processes.snapshot())
    for ruleID in ["gradle.cache", "swiftpm.build-folder", "node_modules", "npm.cache"] {
      #expect(apps.owner(ruleID) == nil)
    }
    #expect(listings.withLock { $0 } == 1)
  }

  @Test func aSnapshotOfNothingListedCountsAsRunning() {
    #expect(list(nil).snapshot().isRunning("xcodebuild"))
  }

  @Test func readsTheArgumentsAndLeavesTheEnvironmentOut() {
    var buffer: [UInt8] = [2, 0, 0, 0]
    buffer += Array("/usr/bin/tool\0\0\0tool\0--flag\0SECRET=xcodebuild\0".utf8)
    #expect(ProcessList.command(from: buffer) == "tool --flag")
  }

  @Test func findsARealProcessAndLosesItWhenItEnds() throws {
    let marker = "vassoura-test-\(UUID().uuidString)"
    let process = Process()
    // One process that waits on its input. A shell would start another, which shows the
    // same command line for a moment and can outlive it.
    process.executableURL = URL(filePath: "/bin/cat")
    process.arguments = ["-", marker]
    process.standardInput = Pipe()
    try process.run()
    defer { process.terminate() }
    #expect(ProcessList.live.isRunning(marker))
    process.terminate()
    process.waitUntilExit()
    #expect(!ProcessList.live.isRunning(marker))
  }
}

struct RunnerJobHoldsBackCleaningTests {
  @Test func anyFolderWaitsForARunningJob() {
    let processes = list([entry("Runner.Worker", "Runner.Worker spawnclient")])
    let apps = RunningApps.live(processes: processes)
    for ruleID in ["", "npm.cache", "node_modules", "runner.work"] {
      #expect(apps.owner(ruleID) == String(localized: .cleanBlockingOwnerRunnerJob))
    }
    #expect(RunningApps.live(processes: list([entry("zsh", "zsh")])).owner("npm.cache") == nil)
  }
}
