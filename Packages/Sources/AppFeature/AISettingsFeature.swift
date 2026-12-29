import ClassifierKit
import ComposableArchitecture
import Foundation
import LogKit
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
    /// What the server offers, to choose from. Empty when it wasn't asked.
    public var models: [String] = []

    public var service: ServicePreset { ServicePreset(address: settings.address) }

    public init() {}
  }

  public enum Action: Equatable {
    case onAppear
    case providerSelected(AISettings.Provider)
    case serviceSelected(ServicePreset)
    case addressChanged(String)
    case modelChanged(String)
    case limitChanged(Int)
    case keyTextChanged(String)
    case saveKeyTapped
    case testTapped
    case modelsLoaded([String])
    case tested(TestResult)
    case removeKeyTapped
  }

  private enum CancelID { case test, models }

  @Dependency(\.aiClient) var aiClient

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .onAppear:
        // The main window may have saved an approval since.
        state.settings = aiClient.settings()
        state.isAppleAvailable = aiClient.isAppleAvailable()
        state.hasKey = aiClient.hasKey(state.settings.provider)
        // A server on this Mac is asked at once: nothing leaves it.
        guard state.settings.provider == .openAICompatible,
          OpenAIServer(address: state.settings.address, model: "any")?.destination == .thisMac
        else { return .none }
        return loadModels(state.settings)

      case let .providerSelected(provider):
        guard provider != state.settings.provider else { return .none }
        // A new choice asks again before anything leaves the Mac.
        // What was typed belongs to the provider it was typed for.
        state.keyText = ""
        state.hasKey = aiClient.hasKey(provider)
        state.models = []
        return change(&state) {
          $0.provider = provider
          $0.approvedAddress = nil
        }

      case let .serviceSelected(service):
        guard let address = service.address, service != state.service else { return .none }
        // A model of one service means nothing to another.
        state.settings.model = ""
        return .send(.addressChanged(address))

      case let .addressChanged(address):
        guard address != state.settings.address else { return .none }
        state.models = []
        return change(&state) {
          $0.address = address
          $0.approvedAddress = nil
        }

      case let .modelChanged(model):
        return change(&state) {
          if $0.provider == .anthropic { $0.anthropicModel = model } else { $0.model = model }
        }

      case let .limitChanged(limit):
        return change(&state) { $0.requestsPerScan = min(max(limit, 1), 200) }

      case let .keyTextChanged(text):
        state.keyText = text
        state.test = nil
        return .none

      case .saveKeyTapped:
        _ = saveTypedKey(&state)
        return .none

      case .testTapped:
        guard saveTypedKey(&state) else { return .none }
        state.test = .testing
        let settings = state.settings
        return .run { [aiClient] send in
          try await aiClient.test(settings)
          await send(.tested(.works))
          if settings.provider == .openAICompatible {
            await send(.modelsLoaded(Self.models(settings, from: aiClient)))
          }
        } catch: { [aiClient] error, send in
          await send(.tested(.failed(AIClient.words(for: error))))
          // With a wrong name, the list is what helps.
          if error as? KeyTestFailure == .unknownModel {
            await send(.modelsLoaded(Self.models(settings, from: aiClient)))
          }
        }
        .cancellable(id: CancelID.test, cancelInFlight: true)

      case let .modelsLoaded(models):
        state.models = models
        return .none

      case let .tested(result):
        state.test = result
        return .none

      case .removeKeyTapped:
        do {
          try aiClient.removeKey(state.settings.provider)
        } catch {
          state.test = .failed(AIClient.words(for: error))
          return .none
        }
        state.hasKey = false
        state.test = nil
        if state.settings.provider == .openAICompatible {
          state.settings.keyAddress = nil
          aiClient.saveSettings(state.settings)
        }
        return .none
      }
    }
  }

  private func loadModels(_ settings: AISettings) -> Effect<Action> {
    .run { [aiClient] send in
      await send(.modelsLoaded(Self.models(settings, from: aiClient)))
    }
    .cancellable(id: CancelID.models, cancelInFlight: true)
  }

  /// An empty list when the provider can't be asked: the model can be typed.
  private static func models(_ settings: AISettings, from aiClient: AIClient) async -> [String] {
    do {
      return try await aiClient.models(settings)
    } catch {
      ModuleLog.classifier.failure("The provider's models couldn't be listed", error)
      return []
    }
  }

  /// Keeps what was typed, if it is a key. False if the Keychain refused it.
  private func saveTypedKey(_ state: inout State) -> Bool {
    guard let key = APIKey(state.keyText) else { return true }
    do {
      try aiClient.saveKey(key, state.settings.provider)
    } catch {
      ModuleLog.classifier.failure("The key couldn't be saved", error)
      state.test = .failed(AIClient.words(for: error))
      return false
    }
    state.keyText = ""
    state.hasKey = true
    state.test = nil
    if state.settings.provider == .openAICompatible {
      state.settings.keyAddress = state.settings.address
      aiClient.saveSettings(state.settings)
    }
    return true
  }

  /// A test result speaks for the settings it was made with.
  private func change(_ state: inout State, _ edit: (inout AISettings) -> Void) -> Effect<Action> {
    edit(&state.settings)
    state.test = nil
    aiClient.saveSettings(state.settings)
    return .merge(.cancel(id: CancelID.test), .cancel(id: CancelID.models))
  }
}
