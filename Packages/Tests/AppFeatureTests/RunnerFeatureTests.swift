@testable import AppFeature
import ComposableArchitecture
import Foundation
import RunnerKit
import Testing

@MainActor
struct RunnerFeatureTests {
  private let folder = URL(filePath: "/runner", directoryHint: .isDirectory)

  private var runner: Runner {
    Runner(folder: folder, name: "mini", repositoryURL: "", workFolder: folder.appending(path: "_work"))
  }

  @Test func showsTheRunningRunner() async {
    let usage = RunnerUsage(work: 3, tools: 2, logs: 1)
    let store = TestStore(initialState: RunnerFeature.State()) {
      RunnerFeature()
    } withDependencies: {
      $0.runner.running = { [folder] in [folder] }
      $0.runner.read = { [runner] _ in runner }
      $0.runner.isInJob = { true }
      $0.runner.jobs = { [] }
      $0.runner.hooksAreCreated = { false }
      $0.runner.usage = { _ in usage }
    }

    await store.send(.appeared) {
      $0.runner = runner
      $0.isInJob = true
    }
    await store.receive(.measured(usage)) { $0.usage = usage }
  }

  @Test func refusesAFolderWithoutARunner() async {
    let store = TestStore(initialState: RunnerFeature.State()) {
      RunnerFeature()
    } withDependencies: {
      $0.runner.read = { _ in nil }
    }

    await store.send(.folderPicked(folder)) { $0.problem = .notARunner }
  }

  @Test func saysSoWhenTheScriptsCannotBeCreated() async {
    let store = TestStore(initialState: RunnerFeature.State()) {
      RunnerFeature()
    } withDependencies: {
      $0.runner.createHooks = { throw CocoaError(.fileWriteNoPermission) }
      $0.runner.hooksAreCreated = { false }
    }

    await store.send(.createScriptsTapped) { $0.problem = .scriptsNotCreated }
  }
}
