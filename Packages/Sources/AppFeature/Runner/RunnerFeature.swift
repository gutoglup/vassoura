import ComposableArchitecture
import FolderAccessKit
import Foundation
import LogKit
import RunnerKit

/// The self-hosted runner of this Mac: what it takes up, whether it is in a
/// job, and the hooks that keep a history of jobs.
@Reducer
public struct RunnerFeature {
  @ObservableState
  public struct State: Equatable {
    /// The folder the person picked, for when the runner isn't running.
    @Shared(.appStorage("runnerFolder")) public var pickedFolder = ""
    public var runner: Runner?
    public var isInJob = false
    public var usage: RunnerUsage?
    public var repositories: [RepositoryJobs] = []
    public var hooksAreCreated = false
    /// The sandboxed app shows the command that creates the scripts.
    public var isSandboxed = false
    /// The sandbox hides the scripts and the notes without the home folder.
    public var needsHomeFolder = false
    public var problem: Problem?

    public init() {}
  }

  public enum Problem: Equatable, Sendable {
    case notARunner
    case scriptsNotCreated
  }

  public enum Action: Equatable {
    case appeared
    case refreshTapped
    case folderPicked(URL)
    case forgetFolderTapped
    case createScriptsTapped
    case copyTapped(String)
    case measured(RunnerUsage)
  }

  private enum CancelID { case measure }

  @Dependency(\.runner) var client
  @Dependency(\.fileActions) var fileActions
  @Dependency(\.folderAccess) var folderAccess

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .appeared, .refreshTapped:
        state.problem = nil
        return refresh(&state)

      case .folderPicked(let folder):
        guard client.read(folder) != nil else {
          state.problem = .notARunner
          return .none
        }
        state.problem = nil
        state.$pickedFolder.withLock { $0 = folder.path(percentEncoded: false) }
        return refresh(&state)

      case .forgetFolderTapped:
        state.$pickedFolder.withLock { $0 = "" }
        return refresh(&state)

      case .createScriptsTapped:
        guard !state.isSandboxed else { return .none }
        do {
          try client.createHooks()
          state.problem = nil
        } catch {
          ModuleLog.app.failure("The runner scripts couldn't be created", error)
          state.problem = .scriptsNotCreated
        }
        state.hooksAreCreated = client.hooksAreCreated()
        return .none

      case .copyTapped(let text):
        return .run { [fileActions] _ in await fileActions.copyText(text) }

      case .measured(let usage):
        state.usage = usage
        return .none
      }
    }
  }

  private func refresh(_ state: inout State) -> Effect<Action> {
    let picked = state.pickedFolder.isEmpty ? [] : [URL(filePath: state.pickedFolder, directoryHint: .isDirectory)]
    let runner = (picked + client.running()).lazy.compactMap { client.read($0) }.first
    if runner?.folder != state.runner?.folder { state.usage = nil }
    state.runner = runner
    state.isInJob = client.isInJob()
    state.repositories = RepositoryJobs.grouped(client.jobs())
    state.hooksAreCreated = client.hooksAreCreated()
    state.isSandboxed = folderAccess.isSandboxed()
    state.needsHomeFolder =
      state.isSandboxed && !folderAccess.folders().contains { $0.kind == .home && $0.isGranted }
    guard let runner else { return .cancel(id: CancelID.measure) }
    return .run { [client] send in await send(.measured(await client.usage(runner))) }
      .cancellable(id: CancelID.measure, cancelInFlight: true)
  }
}
