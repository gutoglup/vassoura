import AutomationKit
import ComposableArchitecture
import FolderAccessKit
import Foundation
import LogKit

/// The settings of the scheduled cleanup. Saving them is all it does: the
/// cleanup itself runs in the launch agent.
@Reducer
public struct AutomationFeature {
  @ObservableState
  public struct State: Equatable {
    public var policy = AutomationPolicy()
    public var needsApproval = false
    public var runsCommands = true
    public var problem: String?

    public init() {}
  }

  public enum Action: Equatable {
    case onAppear
    case enabledToggled(Bool)
    case frequencySelected(AutomationPolicy.Frequency)
    case hourSelected(Int)
    case limitChanged(AutomationPolicy.Category, AutomationPolicy.Limit)
    case agentChanged(AgentStatus)
    case agentFailed
    case openLoginItemsTapped
  }

  private enum CancelID { case agent }

  @Dependency(\.automation) var automation
  @Dependency(\.folderAccess) var folderAccess

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .onAppear:
        state.policy = automation.policy()
        state.runsCommands = !folderAccess.isSandboxed()
        // The system may have dropped or blocked the agent since.
        return state.policy.isEnabled ? setAgent(true) : .none

      case let .enabledToggled(isOn):
        state.policy.isEnabled = isOn
        state.problem = nil
        guard save(&state) else { return .none }
        return setAgent(isOn)

      case let .frequencySelected(frequency):
        state.policy.frequency = frequency
        _ = save(&state)
        return .none

      case let .hourSelected(hour):
        state.policy.hour = hour
        _ = save(&state)
        return .none

      case let .limitChanged(category, limit):
        state.policy[category] = limit
        _ = save(&state)
        return .none

      case .openLoginItemsTapped:
        return .run { [automation] _ in await automation.openLoginItems() }

      case let .agentChanged(status):
        state.needsApproval = status == .needsApproval
        return .none

      case .agentFailed:
        state.problem = String(localized: .automationScheduleErrorRejected)
        state.policy.isEnabled = false
        _ = save(&state)
        return .none
      }
    }
  }

  private func save(_ state: inout State) -> Bool {
    do {
      try automation.save(state.policy)
      return true
    } catch {
      ModuleLog.app.failure("The automation settings couldn't be saved", error)
      state.problem = String(localized: .automationSettingsErrorNotSaved)
      state.policy = automation.policy()
      return false
    }
  }

  private func setAgent(_ isOn: Bool) -> Effect<Action> {
    .run { [automation] send in
      await send(.agentChanged(try await automation.setAgent(isOn)))
    } catch: { error, send in
      ModuleLog.app.failure("The scheduled cleanup couldn't be turned on or off", error)
      // Turning it off can fail too; the saved policy already stops any run.
      if isOn { await send(.agentFailed) }
    }
    .cancellable(id: CancelID.agent, cancelInFlight: true)
  }
}
