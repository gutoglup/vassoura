import ClassifierKit
import ComposableArchitecture
import Foundation
import SecretsKit

/// The AI tab of Settings. Every change is saved at once.
@Reducer
public struct AISettingsFeature {
  public enum TestResult: Equatable, Sendable {
    case testing
    case works
    case failed(String)
  }

  @ObservableState
  public struct State: Equatable {
    public var settings = AISettings()
    public var isAppleAvailable = false
    public var hasKey = false
    /// What is being typed. It is cleared once it is in the Keychain.
    public var keyText = ""
    public var test: TestResult?

    public init() {}
  }

  public enum Action: Equatable {
    case onAppear
    case providerSelected(AISettings.Provider)
    case addressChanged(String)
    case modelChanged(String)
    case limitChanged(Int)
    case keyTextChanged(String)
    case testTapped
    case tested(TestResult)
    case removeKeyTapped
  }

  private enum CancelID { case test }

  @Dependency(\.aiClient) var aiClient

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .onAppear:
        // The main window may have saved an approval since.
        state.settings = aiClient.settings()
        state.isAppleAvailable = aiClient.isAppleAvailable()
        state.hasKey = aiClient.hasKey()
        return .none

      case let .providerSelected(provider):
        guard provider != state.settings.provider else { return .none }
        // A new choice asks again before anything leaves the Mac.
        return change(&state) {
          $0.provider = provider
          $0.approvedAddress = nil
        }

      case let .addressChanged(address):
        guard address != state.settings.address else { return .none }
        return change(&state) {
          $0.address = address
          $0.approvedAddress = nil
        }

      case let .modelChanged(model):
        return change(&state) { $0.model = model }

      case let .limitChanged(limit):
        return change(&state) { $0.requestsPerScan = min(max(limit, 1), 200) }

      case let .keyTextChanged(text):
        state.keyText = text
        state.test = nil
        return .none

      case .testTapped:
        if let key = APIKey(state.keyText) {
          do {
            try aiClient.saveKey(key)
          } catch {
            state.test = .failed(AIClient.words(for: error))
            return .none
          }
          state.keyText = ""
          state.hasKey = true
          state.settings.keyAddress = state.settings.address
          aiClient.saveSettings(state.settings)
        }
        state.test = .testing
        return .run { [aiClient, settings = state.settings] send in
          try await aiClient.test(settings)
          await send(.tested(.works))
        } catch: { error, send in
          await send(.tested(.failed(AIClient.words(for: error))))
        }
        .cancellable(id: CancelID.test, cancelInFlight: true)

      case let .tested(result):
        state.test = result
        return .none

      case .removeKeyTapped:
        do {
          try aiClient.removeKey()
        } catch {
          state.test = .failed(AIClient.words(for: error))
          return .none
        }
        state.hasKey = false
        state.test = nil
        state.settings.keyAddress = nil
        aiClient.saveSettings(state.settings)
        return .none
      }
    }
  }

  /// A test result speaks for the settings it was made with.
  private func change(_ state: inout State, _ edit: (inout AISettings) -> Void) -> Effect<Action> {
    edit(&state.settings)
    state.test = nil
    aiClient.saveSettings(state.settings)
    return .cancel(id: CancelID.test)
  }
}
