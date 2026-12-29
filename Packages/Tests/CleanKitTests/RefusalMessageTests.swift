import CleanKit
import Testing

/// The messages come from this module's own catalog. A lookup that fails shows
/// the key instead, or only the argument.
struct RefusalMessageTests {
  @Test(arguments: [
    CleanRefusal.runningAsRoot, .missing, .symbolicLink, .outsideHome, .protected, .userData,
    .repository, .changedSinceReview, .noOfficialCommand, .historyUnavailable,
  ])
  func messageIsNotTheKey(_ refusal: CleanRefusal) {
    #expect(!refusal.message.hasPrefix("clean."))
    #expect(refusal.message.contains(" "))
  }

  @Test(arguments: [
    CleanRefusal.appRunning("Sample"), .commandNotFound("Sample"), .commandFailed("Sample"), .commandTimedOut("Sample"),
    .commandStopped("Sample"), .failed("Sample"),
  ])
  func messageKeepsTheArgumentInsideASentence(_ refusal: CleanRefusal) {
    #expect(refusal.message.contains("Sample"))
    #expect(refusal.message.count > "Sample".count)
    #expect(!refusal.message.hasPrefix("clean."))
  }
}
