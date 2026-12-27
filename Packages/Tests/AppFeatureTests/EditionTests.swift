@testable import AppFeature
import Testing

struct EditionTests {
  @Test func followsTheBuildAndTheSandbox() {
    #expect(Edition.current(isDebug: true, isSandboxed: false) == .development)
    #expect(Edition.current(isDebug: true, isSandboxed: true) == .development)
    #expect(Edition.current(isDebug: false, isSandboxed: true) == .appStore)
    #expect(Edition.current(isDebug: false, isSandboxed: false) == .direct)
  }

  @Test func namesEachEditionApart() {
    #expect(Set(Edition.allCases.map(\.title)).count == Edition.allCases.count)
  }
}
