@testable import AppFeature
import ClassifierKit
import ComposableArchitecture
import Testing

@MainActor
struct AISetupTests {
  private func store(saved: LockIsolated<[AISettings.Provider]>) -> TestStoreOf<AppFeature> {
    TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.aiClient.saveSettings = { settings in saved.withValue { $0.append(settings.provider) } }
      $0.aiClient.hasKey = { _ in false }
    }
  }

  @Test func skippingChoosesNothing() async {
    let saved = LockIsolated<[AISettings.Provider]>([])
    let store = store(saved: saved)
    await store.send(.setUpAITapped) { $0.aiSetup = AISettingsFeature.State() }
    await store.send(\.aiSetup.dismiss) { $0.aiSetup = nil }
    #expect(saved.value.isEmpty)
  }

  @Test func finishingKeepsTheChoiceAndStillAsksForApproval() async {
    let saved = LockIsolated<[AISettings.Provider]>([])
    let store = store(saved: saved)
    await store.send(.setUpAITapped) { $0.aiSetup = AISettingsFeature.State() }
    await store.send(\.aiSetup.providerSelected, .anthropic) {
      $0.aiSetup?.settings.provider = .anthropic
    }
    #expect(store.state.aiSetup?.settings.approvedAddress == nil)
    await store.send(\.aiSetup.dismiss) { $0.aiSetup = nil }
    #expect(saved.value == [.anthropic])
  }
}
