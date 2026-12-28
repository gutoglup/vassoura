@testable import AppFeature
import AutomationKit
import ComposableArchitecture
import Testing

@MainActor
@Suite("AutomationFeature")
struct AutomationFeatureTests {
  @Test func turningItOnSavesAndRegistersTheAgent() async {
    let saved = LockIsolated<[Bool]>([])
    let store = TestStore(initialState: AutomationFeature.State()) {
      AutomationFeature()
    } withDependencies: {
      $0.automation.save = { policy in saved.withValue { $0.append(policy.isEnabled) } }
      $0.automation.setAgent = { _ in .needsApproval }
    }

    await store.send(.enabledToggled(true)) { $0.policy.isEnabled = true }
    await store.receive(.agentChanged(.needsApproval)) { $0.needsApproval = true }
    #expect(saved.value == [true])
  }

  @Test func staysOffWhenTheAgentIsRefused() async {
    struct Refused: Error {}
    let store = TestStore(initialState: AutomationFeature.State()) {
      AutomationFeature()
    } withDependencies: {
      $0.automation.save = { _ in }
      $0.automation.setAgent = { _ in throw Refused() }
    }

    await store.send(.enabledToggled(true)) { $0.policy.isEnabled = true }
    await store.receive(.agentFailed) {
      $0.policy.isEnabled = false
      $0.problem = String(localized: .automationScheduleErrorRejected)
    }
  }

  @Test func theApprovalNoticeLeadsToLoginItems() async {
    let opened = LockIsolated(0)
    let store = TestStore(initialState: AutomationFeature.State()) {
      AutomationFeature()
    } withDependencies: {
      $0.automation.openLoginItems = { opened.withValue { $0 += 1 } }
    }
    await store.send(.openLoginItemsTapped)
    #expect(opened.value == 1)
  }
}
