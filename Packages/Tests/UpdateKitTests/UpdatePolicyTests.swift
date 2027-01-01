import Testing
import UpdateKit

@Suite("Update policy")
struct UpdatePolicyTests {
  @Test("Automatic checks wait for the consent")
  func consentFirst() {
    let policy = UpdatePolicy(automaticChecksAgreed: false, automaticChecksEnabled: true, cleanupRunning: false)
    #expect(!policy.mayCheckAutomatically())
  }

  @Test("Automatic checks need the setting on")
  func settingOn() {
    let policy = UpdatePolicy(automaticChecksAgreed: true, automaticChecksEnabled: false, cleanupRunning: false)
    #expect(!policy.mayCheckAutomatically())
  }

  @Test("Automatic checks run once agreed and enabled")
  func automaticAllowed() {
    let policy = UpdatePolicy(automaticChecksAgreed: true, automaticChecksEnabled: true, cleanupRunning: false)
    #expect(policy.mayCheckAutomatically())
  }

  @Test("No check or install during a cleanup")
  func cleanupBlocksEverything() {
    let policy = UpdatePolicy(automaticChecksAgreed: true, automaticChecksEnabled: true, cleanupRunning: true)
    #expect(!policy.mayCheckAutomatically())
    #expect(!policy.mayCheckByHand())
    #expect(!policy.mayQuitToInstall())
  }

  @Test("A check by hand needs no consent, only no cleanup")
  func byHandAllowed() {
    let policy = UpdatePolicy(automaticChecksAgreed: false, automaticChecksEnabled: false, cleanupRunning: false)
    #expect(policy.mayCheckByHand())
    #expect(policy.mayQuitToInstall())
  }
}
